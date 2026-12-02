// control_unit.v -- the FSM that sequences every instruction
// Owner: member C
// Spec: Section 6. Port list is FROZEN.
//
// BASELINE MICROARCHITECTURE: 3-state multi-cycle FSM
//
//            +---------+     +-----------+     +-------------+
//   reset -->|  FETCH  |---->|  EXECUTE  |---->|  WRITEBACK  |--+
//            +---------+     +-----------+     +-------------+  |
//                 ^                              |   ^    |     |
//                 |          (every instr except |   |    |     |
//                 +----------- HLT, once commit) +   +----+     |
//                                          IN/OUT & !io_ready   |
//                                              (stall)          |
//                                                    HLT  +-----v-----+
//                                                         |  HALTED   |--+
//                                                         +-----------+  | (forever)
//                                                                ^-------+
//
//  FETCH     : PC (held) addresses instr_memory; imem_data settles and
//              acts as the instruction register. No enables.
//  EXECUTE   : decoder fields, register-file reads, ALU result, branch
//              decision and write-back mux settle. No enables.
//  WRITEBACK : the commit cycle. Every enable the instruction needs is
//              high, plus pc_en and retire (one pulse) -- all of the
//              instruction's effects land on the rising edge that ends
//              this cycle. For IN/OUT the request (io_rd/io_wr) is held
//              here and the FSM stays in WRITEBACK, with every enable
//              low, until io_ready = 1 (Mealy-style commit).
//  HALTED    : entered after HLT retires. halted = 1, pc_en = 0, no
//              enables and no retire ever again (until reset).
//
// CPI: 3 cycles for every instruction, 3 + (stall cycles) for IN/OUT.
//
// Outputs are decoded combinationally from (state, opcode, cond, flags,
// io_ready) in an always @(*) block with defaults assigned first, so no
// latch can be inferred.
//
// NOTE: control_unit cannot see io_dir (frozen ports), so for opcode
// 0xE it raises BOTH io_rd and io_wr and rf_we; dsd8_cpu qualifies them
// with io_dir (io_rd & ~dir, io_wr & dir, rf_we & ~(IO & dir)).

module control_unit (
    input  wire       clk,
    input  wire       rst_n,
    input  wire [3:0] opcode,
    input  wire [2:0] cond,
    input  wire [3:0] flags,      // {Z,N,C,V}
    input  wire       io_ready,
    output reg        pc_en,
    output reg        pc_load,
    output reg        rf_we,
    output reg        mem_we,
    output reg        io_rd,
    output reg        io_wr,
    output reg        flags_we,
    output reg  [1:0] wb_sel,     // 0=ALU 1=DMEM 2=imm8 3=io_rdata
    output reg        halted,
    output reg        retire
);

    // ---- opcodes (full map kept for readability; not all are referenced) ----
    /* verilator lint_off UNUSEDPARAM */
    localparam [3:0] OP_NOP = 4'h0, OP_LDI = 4'h1, OP_LD  = 4'h2, OP_ST  = 4'h3,
                     OP_ADD = 4'h4, OP_SUB = 4'h5, OP_AND = 4'h6, OP_OR  = 4'h7,
                     OP_XOR = 4'h8, OP_SHL = 4'h9, OP_SHR = 4'hA, OP_CMP = 4'hB,
                     OP_JMP = 4'hC, OP_BCC = 4'hD, OP_IO  = 4'hE, OP_HLT = 4'hF;
    /* verilator lint_on UNUSEDPARAM */

    // ---- states ----
    localparam [1:0] S_FETCH  = 2'd0,
                     S_EXEC   = 2'd1,
                     S_WB     = 2'd2,
                     S_HALTED = 2'd3;

    reg [1:0] state, next_state;

    // ---- process 1: state register (synchronous, active-low reset) ----
    always @(posedge clk) begin
        if (!rst_n) state <= S_FETCH;
        else        state <= next_state;
    end

    // ---- instruction classes ----
    wire is_alu    = (opcode >= OP_ADD) && (opcode <= OP_CMP);   // 0x4..0xB set flags
    wire writes_rf = (opcode == OP_LDI) || (opcode == OP_LD) ||
                     ((opcode >= OP_ADD) && (opcode <= OP_SHR)) ||  // not CMP
                     (opcode == OP_IO);                          // IN only (qualified in glue)
    wire is_io     = (opcode == OP_IO);
    wire is_hlt    = (opcode == OP_HLT);

    // ---- branch decision: from the COMMITTED flags {Z,N,C,V} ----
    wire flag_z = flags[3];
    wire flag_n = flags[2];
    wire flag_c = flags[1];
    wire flag_v = flags[0];
    reg  cond_true;
    always @(*) begin
        case (cond)
            3'b000:  cond_true =  flag_z;   // BEQ
            3'b001:  cond_true = ~flag_z;   // BNE
            3'b010:  cond_true =  flag_c;   // BCS
            3'b011:  cond_true = ~flag_c;   // BCC
            3'b100:  cond_true =  flag_n;   // BMI
            3'b101:  cond_true = ~flag_n;   // BPL
            3'b110:  cond_true =  flag_v;   // BVS
            default: cond_true = ~flag_v;   // BVC
        endcase
    end
    wire take_branch = (opcode == OP_JMP) || ((opcode == OP_BCC) && cond_true);

    // an I/O instruction may only commit in the cycle io_ready = 1
    wire commit_ok = !is_io || io_ready;

    // ---- process 2: next-state logic ----
    always @(*) begin
        next_state = state;
        case (state)
            S_FETCH:  next_state = S_EXEC;
            S_EXEC:   next_state = S_WB;
            S_WB: begin
                if (!commit_ok)  next_state = S_WB;       // stall: wait for io_ready
                else if (is_hlt) next_state = S_HALTED;
                else             next_state = S_FETCH;
            end
            default:  next_state = S_HALTED;              // S_HALTED is absorbing
        endcase
    end

    // ---- process 3: output logic (defaults first => no latches) ----
    always @(*) begin
        pc_en    = 1'b0;
        pc_load  = 1'b0;
        rf_we    = 1'b0;
        mem_we   = 1'b0;
        io_rd    = 1'b0;
        io_wr    = 1'b0;
        flags_we = 1'b0;
        halted   = (state == S_HALTED);
        retire   = 1'b0;

        // write-back select is a pure function of the opcode
        case (opcode)
            OP_LD:   wb_sel = 2'd1;
            OP_LDI:  wb_sel = 2'd2;
            OP_IO:   wb_sel = 2'd3;
            default: wb_sel = 2'd0;
        endcase

        if (state == S_WB) begin
            // request held for the whole WRITEBACK stay of an IN/OUT
            io_rd = is_io;
            io_wr = is_io;
            if (commit_ok) begin
                retire   = 1'b1;
                pc_en    = !is_hlt;          // HLT freezes the PC on itself
                pc_load  = take_branch;
                rf_we    = writes_rf;
                mem_we   = (opcode == OP_ST);
                flags_we = is_alu;
            end
        end
    end

endmodule
