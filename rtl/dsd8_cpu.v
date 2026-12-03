// dsd8_cpu.v -- 3-stage pipelined DSD-8 core:  IF | EX | WB
// Owner: shared (whole team integrates this together)
// Spec: Section 5.2. Port list is FROZEN -- identical to the baseline.
//
//            IF                  |              EX                         |      WB
//   PC --> instr_memory ---[IF/EX: pc_x, ir_x]--> decode, RF read, bypass,  ---[EX/WB]--> RF write,
//    ^                           |   ALU, DMEM, WB mux, branch, I/O           |   flags write,
//    +---- branch target --------+---------------------------------------------+   retire_*
//
// Pipeline registers (data half; the valid bits live in control_unit):
//   IF/EX : pc_x, ir_x             loaded when pc_en (held during an I/O stall)
//   EX/WB : pc_w, ir_w, rd_w, wd_w, flags_w, mem_we_w, mem_addr_w, mem_data_w
//           loaded every cycle (a bubble is marked invalid by control_unit)
//
// Forwarding (WB -> EX). The register file has no write-through (R14), so
// an instruction in EX that reads the register being written by the
// instruction in WB takes the value from the EX/WB register instead:
//   op_a = (rf_we && rd_w == rs1) ? wd_w : rd1     ALU a, DMEM address
//   op_b = (rf_we && rd_w == ra2) ? wd_w : rd2     ALU b, ST data, OUT data
//   flags_fwd = flags_we ? flags_w : flags_out     branch condition
// Distance-2 dependences need nothing: the register was written at the end
// of the previous cycle. Load-use needs nothing either: DMEM is read in EX,
// so a load's value is in EX/WB one cycle later, exactly like an ALU result.
//
// Stores write data_memory at the end of EX. That is safe: the only
// instruction younger than an EX instruction is in IF, so nothing that
// reaches EX is ever squashed.
//
// Retire: the WB stage. All retire_* come from the EX/WB register, so every
// field describes the instruction retiring in that cycle.

module dsd8_cpu (
    input  wire        clk,
    input  wire        rst_n,

    // ---- instruction fetch interface ----
    output wire [8:0]  imem_addr,
    input  wire [15:0] imem_data,

    // ---- I/O bus (Section 7) ----
    output wire [7:0]  io_port,
    output wire [7:0]  io_wdata,
    input  wire [7:0]  io_rdata,
    output wire        io_rd,
    output wire        io_wr,
    input  wire        io_ready,

    // ---- status and trace ----
    output wire        halted,
    output wire        retire,
    output wire [8:0]  retire_pc,
    output wire [15:0] retire_ir,
    output wire        retire_rf_we,
    output wire [2:0]  retire_rf_addr,
    output wire [7:0]  retire_rf_data,
    output wire        retire_mem_we,
    output wire [7:0]  retire_mem_addr,
    output wire [7:0]  retire_mem_data,
    output wire [3:0]  retire_flags
);

    // ==================================================================
    // control (valid bits + every enable)
    // ==================================================================
    wire        pc_en, pc_load, cu_rf_we, mem_we, cu_io_rd, cu_io_wr, flags_we;
    wire [1:0]  wb_sel;
    wire [3:0]  opcode;
    wire [2:0]  cond;
    wire [3:0]  flags_fwd;

    control_unit u_cu (
        .clk      (clk),
        .rst_n    (rst_n),
        .opcode   (opcode),
        .cond     (cond),
        .flags    (flags_fwd),
        .io_ready (io_ready),
        .pc_en    (pc_en),
        .pc_load  (pc_load),
        .rf_we    (cu_rf_we),
        .mem_we   (mem_we),
        .io_rd    (cu_io_rd),
        .io_wr    (cu_io_wr),
        .flags_we (flags_we),
        .wb_sel   (wb_sel),
        .halted   (halted),
        .retire   (retire)
    );

    // ==================================================================
    // IF stage
    // ==================================================================
    wire [8:0] pc;
    wire [8:0] addr9;
    reg  [8:0] pc_x;
    wire [8:0] branch_target = (opcode == 4'hF) ? pc_x : addr9;   // HLT: park the PC on itself

    prog_counter u_pc (
        .clk         (clk),
        .rst_n       (rst_n),
        .pc_en       (pc_en),
        .pc_load     (pc_load),
        .branch_addr (branch_target),
        .pc          (pc)
    );
    assign imem_addr = pc;

    // ---- IF/EX pipeline register ----
    reg [15:0] ir_x;
    always @(posedge clk) begin
        if (!rst_n) begin
            pc_x <= 9'h000;
            ir_x <= 16'h0000;
        end else if (pc_en) begin
            pc_x <= pc;
            ir_x <= imem_data;
        end
    end

    // ==================================================================
    // EX stage
    // ==================================================================
    wire [2:0] rd, rs1, rs2;
    wire [7:0] imm8, port;
    wire       io_dir;

    instr_decoder u_dec (
        .instr  (ir_x),
        .opcode (opcode),
        .rd     (rd),
        .rs1    (rs1),
        .rs2    (rs2),
        .imm8   (imm8),
        .addr9  (addr9),
        .cond   (cond),
        .port   (port),
        .io_dir (io_dir)
    );

    wire [2:0] ra2 = ((opcode == 4'h3) || (opcode == 4'hE)) ? rd : rs2;   // ST / OUT data reg

    // EX/WB register (declared here: the bypass reads it)
    reg [8:0]  pc_w;
    reg [15:0] ir_w;
    reg [2:0]  rd_w;
    reg [7:0]  wd_w;
    reg [3:0]  flags_w;
    reg        mem_we_w;
    reg [7:0]  mem_addr_w, mem_data_w;

    wire       is_out_w = (ir_w[15:12] == 4'hE) && ir_w[8];
    wire       rf_we    = cu_rf_we & ~is_out_w;         // WB-stage register write

    wire [7:0] rd1, rd2;
    register_file u_rf (
        .clk   (clk),
        .rst_n (rst_n),
        .ra1   (rs1),
        .ra2   (ra2),
        .rd1   (rd1),
        .rd2   (rd2),
        .we    (rf_we),
        .wa    (rd_w),
        .wd    (wd_w)
    );

    // ---- WB -> EX bypass ----
    wire       fwd_a = rf_we && (rd_w == rs1);
    wire       fwd_b = rf_we && (rd_w == ra2);
    wire [7:0] op_a  = fwd_a ? wd_w : rd1;
    wire [7:0] op_b  = fwd_b ? wd_w : rd2;

    wire [3:0] flags_out;
    assign flags_fwd = flags_we ? flags_w : flags_out;

    // ---- execute ----
    wire [7:0] alu_result;
    wire       alu_z, alu_n, alu_c, alu_v;
    wire [3:0] alu_flags = {alu_z, alu_n, alu_c, alu_v};

    alu u_alu (
        .a      (op_a),
        .b      (op_b),
        .op     (opcode),
        .result (alu_result),
        .flag_z (alu_z),
        .flag_n (alu_n),
        .flag_c (alu_c),
        .flag_v (alu_v)
    );

    wire [7:0] dmem_rdata;
    data_memory u_dmem (
        .clk   (clk),
        .addr  (op_a),          // address = R[rs1] (bypassed)
        .we    (mem_we),        // store commits at the end of EX
        .wdata (op_b),          // data    = R[bits 11:9] (bypassed)
        .rdata (dmem_rdata)
    );

    reg [7:0] wd_x;              // write-back value, computed in EX
    always @(*) begin
        case (wb_sel)
            2'd0:    wd_x = alu_result;
            2'd1:    wd_x = dmem_rdata;
            2'd2:    wd_x = imm8;
            default: wd_x = io_rdata;
        endcase
    end

    // ---- I/O (EX stage; held by the freeze while io_ready = 0) ----
    assign io_rd    = cu_io_rd & ~io_dir;
    assign io_wr    = cu_io_wr &  io_dir;
    assign io_port  = port;
    assign io_wdata = op_b;

    // ---- EX/WB pipeline register ----
    always @(posedge clk) begin
        if (!rst_n) begin
            pc_w       <= 9'h000;
            ir_w       <= 16'h0000;
            rd_w       <= 3'd0;
            wd_w       <= 8'h00;
            flags_w    <= 4'h0;
            mem_we_w   <= 1'b0;
            mem_addr_w <= 8'h00;
            mem_data_w <= 8'h00;
        end else begin
            pc_w       <= pc_x;
            ir_w       <= ir_x;
            rd_w       <= rd;
            wd_w       <= wd_x;
            flags_w    <= alu_flags;
            mem_we_w   <= mem_we;
            mem_addr_w <= op_a;
            mem_data_w <= op_b;
        end
    end

    // ==================================================================
    // WB stage: flags commit + retire
    // ==================================================================
    flags_reg u_flags (
        .clk       (clk),
        .rst_n     (rst_n),
        .flags_we  (flags_we),
        .flags_in  (flags_w),
        .flags_out (flags_out)
    );

    assign retire_pc       = pc_w;
    assign retire_ir       = ir_w;
    assign retire_rf_we    = rf_we;
    assign retire_rf_addr  = rf_we    ? rd_w       : 3'd0;
    assign retire_rf_data  = rf_we    ? wd_w       : 8'h00;
    assign retire_mem_we   = mem_we_w;
    assign retire_mem_addr = mem_we_w ? mem_addr_w : 8'h00;
    assign retire_mem_data = mem_we_w ? mem_data_w : 8'h00;
    assign retire_flags    = flags_we ? flags_w    : flags_out;

    // verilator lint_off UNUSEDSIGNAL
    wire [7:0] unused_ir_w_low = ir_w[7:0];
    // verilator lint_on UNUSEDSIGNAL

endmodule
