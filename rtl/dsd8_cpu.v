// dsd8_cpu.v -- the processor core: fetch, decode, execute, writeback
// Owner: shared (whole team integrates this together)
// Spec: Section 5.2. Port list is FROZEN -- tb_dsd8.v binds to these names.
//
// BASELINE: 3-state multi-cycle (FETCH -> EXECUTE -> WRITEBACK), see
// control_unit.v. The PC is held on the current instruction for all of
// its cycles and pulsed once (pc_en) in the commit cycle, so imem_data
// acts as the instruction register and pc is retire_pc.
//
// Glue that lives here (guide slide 22):
//   1. write-back mux       wd = {alu_result, dmem_rdata, imm8, io_rdata}[wb_sel]
//   2. read-port-2 select   ra2 = (ST || IN/OUT) ? rd : rs2
//   3. IN/OUT qualification io_rd = cu_io_rd & ~io_dir, io_wr = cu_io_wr & io_dir,
//                           rf_we suppressed for OUT
//   4. retire_* shaping     zero unused fields, flags AFTER the instruction
//
// Retire scheme "A" (guide slide 35): retire is high in the commit cycle,
// all retire_* are combinational and describe that same instruction;
// retire_flags bypasses the ALU flags when flags_we = 1 because
// flags_reg only updates at the end of that cycle.

module dsd8_cpu (
    input  wire        clk,
    input  wire        rst_n,

    // ---- instruction fetch interface ----
    output wire [8:0]  imem_addr,   // program counter
    input  wire [15:0] imem_data,   // instruction word, valid combinationally

    // ---- I/O bus (Section 7) ----
    output wire [7:0]  io_port,     // port number from IR[7:0]
    output wire [7:0]  io_wdata,    // data for OUT
    input  wire [7:0]  io_rdata,    // data for IN
    output wire        io_rd,       // asserted for one access during IN
    output wire        io_wr,       // asserted for one access during OUT
    input  wire        io_ready,    // peripheral ready; low stalls the CPU

    // ---- status and trace ----
    output wire        halted,
    output wire        retire,          // one pulse per retired instruction
    output wire [8:0]  retire_pc,       // PC of the instruction just retired
    output wire [15:0] retire_ir,       // its instruction word
    output wire        retire_rf_we,    // did it write a register?
    output wire [2:0]  retire_rf_addr,
    output wire [7:0]  retire_rf_data,
    output wire        retire_mem_we,   // did it write data memory?
    output wire [7:0]  retire_mem_addr,
    output wire [7:0]  retire_mem_data,
    output wire [3:0]  retire_flags     // {Z,N,C,V} after the instruction
);

    // ------------------------------------------------------------------
    // wires
    // ------------------------------------------------------------------
    wire [8:0]  pc;
    wire [3:0]  opcode;
    wire [2:0]  rd, rs1, rs2, cond;
    wire [7:0]  imm8, port;
    wire [8:0]  addr9;
    wire        io_dir;

    wire [2:0]  ra2;
    wire [7:0]  rd1, rd2;
    wire [7:0]  alu_result;
    wire        alu_z, alu_n, alu_c, alu_v;
    wire [3:0]  alu_flags = {alu_z, alu_n, alu_c, alu_v};
    wire [3:0]  flags_out;
    wire [7:0]  dmem_rdata;
    reg  [7:0]  wd;

    wire        pc_en, pc_load, cu_rf_we, mem_we, cu_io_rd, cu_io_wr, flags_we;
    wire [1:0]  wb_sel;
    wire        rf_we;

    // ------------------------------------------------------------------
    // fetch
    // ------------------------------------------------------------------
    prog_counter u_pc (
        .clk         (clk),
        .rst_n       (rst_n),
        .pc_en       (pc_en),
        .pc_load     (pc_load),
        .branch_addr (addr9),
        .pc          (pc)
    );
    assign imem_addr = pc;

    // ------------------------------------------------------------------
    // decode
    // ------------------------------------------------------------------
    instr_decoder u_dec (
        .instr  (imem_data),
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

    // glue 2: ST and IN/OUT keep their data register in bits 11:9
    assign ra2 = ((opcode == 4'h3) || (opcode == 4'hE)) ? rd : rs2;

    // ------------------------------------------------------------------
    // register file, ALU, flags, data memory
    // ------------------------------------------------------------------
    register_file u_rf (
        .clk   (clk),
        .rst_n (rst_n),
        .ra1   (rs1),
        .ra2   (ra2),
        .rd1   (rd1),
        .rd2   (rd2),
        .we    (rf_we),
        .wa    (rd),
        .wd    (wd)
    );

    alu u_alu (
        .a      (rd1),
        .b      (rd2),
        .op     (opcode),
        .result (alu_result),
        .flag_z (alu_z),
        .flag_n (alu_n),
        .flag_c (alu_c),
        .flag_v (alu_v)
    );

    flags_reg u_flags (
        .clk       (clk),
        .rst_n     (rst_n),
        .flags_we  (flags_we),
        .flags_in  (alu_flags),
        .flags_out (flags_out)
    );

    data_memory u_dmem (
        .clk   (clk),
        .addr  (rd1),          // address = R[rs1]
        .we    (mem_we),
        .wdata (rd2),          // data    = R[bits 11:9] via ra2 select
        .rdata (dmem_rdata)
    );

    // glue 1: write-back mux
    always @(*) begin
        case (wb_sel)
            2'd0:    wd = alu_result;
            2'd1:    wd = dmem_rdata;
            2'd2:    wd = imm8;
            default: wd = io_rdata;
        endcase
    end

    // ------------------------------------------------------------------
    // control
    // ------------------------------------------------------------------
    control_unit u_cu (
        .clk      (clk),
        .rst_n    (rst_n),
        .opcode   (opcode),
        .cond     (cond),
        .flags    (flags_out),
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

    // glue 3: IN/OUT qualification by io_dir (control_unit cannot see it)
    wire is_out = (opcode == 4'hE) && io_dir;
    assign rf_we    = cu_rf_we & ~is_out;
    assign io_rd    = cu_io_rd & ~io_dir;
    assign io_wr    = cu_io_wr &  io_dir;
    assign io_port  = port;
    assign io_wdata = rd2;                 // R[bits 11:9]

    // ------------------------------------------------------------------
    // glue 4: retire_* shaping (scheme A -- commit-cycle, combinational)
    // ------------------------------------------------------------------
    assign retire_pc       = pc;
    assign retire_ir       = imem_data;
    assign retire_rf_we    = rf_we;
    assign retire_rf_addr  = rf_we  ? rd   : 3'd0;
    assign retire_rf_data  = rf_we  ? wd   : 8'h00;
    assign retire_mem_we   = mem_we;
    assign retire_mem_addr = mem_we ? rd1  : 8'h00;
    assign retire_mem_data = mem_we ? rd2  : 8'h00;
    assign retire_flags    = flags_we ? alu_flags : flags_out;

endmodule
