// control_unit.v -- PIPELINE CONTROLLER for the 3-stage DSD-8 core
// Owner: member C
// Spec: Section 6. Port list is FROZEN (identical to the baseline).
//
// MICROARCHITECTURE: 3-stage pipeline  IF | EX | WB
//
//   IF  fetch: PC -> instr_memory; {pc, ir} captured into the IF/EX register
//   EX  decode, register read (+ WB->EX bypass), ALU, data-memory access,
//       branch resolution (+ flag bypass), I/O handshake
//   WB  register-file and flags write, retire
//
// The frozen ports carry no "valid" information (all 16 opcodes are real
// instructions, so a bubble cannot be encoded as an opcode). This module
// therefore OWNS the pipeline bookkeeping: it keeps a valid bit for the
// EX and WB stages internally, and every control output is qualified with
// it. dsd8_cpu holds the data half of the pipeline registers.
//
// Inputs are EX-stage quantities: `opcode`/`cond` come from the IF/EX
// instruction register; `flags` are the FORWARDED flags (the WB-stage
// ALU flags if the instruction in WB writes them, else flags_reg).
//
// Outputs and the stage they belong to:
//   pc_en, pc_load          IF   advance / redirect fetch
//   mem_we, io_rd, io_wr,   EX   side effects of the instruction in EX
//   wb_sel                  EX   selects the value latched into EX/WB
//   rf_we, flags_we,        WB   commit of the instruction in WB
//   retire                  WB   one pulse per instruction, in program order
//   halted                       set after HLT retires
//
// Hazard handling:
//   data (RAW, load-use) -- no stall: dsd8_cpu bypasses WB->EX
//   flags (Bcc after a flag-setter) -- no stall: flags bypassed WB->EX
//   control (JMP, taken Bcc) -- resolved in EX; the one instruction fetched
//       behind it is squashed (EX valid <= 0): 1 bubble
//   I/O wait (io_ready = 0) -- IF and EX frozen (pc_en = 0, IF/EX held),
//       a bubble is inserted into WB; the older instruction in WB still
//       completes. The request is held stable until io_ready = 1.
//   HLT -- in EX it redirects the PC to its own address (pc_load with
//       branch_addr = pc of the HLT, chosen in dsd8_cpu), squashes the
//       instruction behind it and stops fetching; it retires from WB and
//       `halted` rises the cycle after. The PC therefore rests on the HLT.
// No structural hazards (Harvard memories, 2R/1W register file).
// Wrong-path instructions only ever reach IF, so they never cause an
// I/O request, a store, or a register/flag write.

module control_unit (
    input  wire       clk,
    input  wire       rst_n,
    input  wire [3:0] opcode,
    input  wire [2:0] cond,
    input  wire [3:0] flags,      // {Z,N,C,V}  (forwarded)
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

    // ---- opcodes ----
    /* verilator lint_off UNUSEDPARAM */
    localparam [3:0] OP_NOP = 4'h0, OP_LDI = 4'h1, OP_LD  = 4'h2, OP_ST  = 4'h3,
                     OP_ADD = 4'h4, OP_SUB = 4'h5, OP_AND = 4'h6, OP_OR  = 4'h7,
                     OP_XOR = 4'h8, OP_SHL = 4'h9, OP_SHR = 4'hA, OP_CMP = 4'hB,
                     OP_JMP = 4'hC, OP_BCC = 4'hD, OP_IO  = 4'hE, OP_HLT = 4'hF;
    /* verilator lint_on UNUSEDPARAM */

    // ---- pipeline state ----
    reg v_x;        // EX stage holds a valid instruction
    reg v_w;        // WB stage holds a valid instruction
    reg w_rf;       // ... which writes a register (IN/OUT qualified in dsd8_cpu)
    reg w_fl;       // ... which writes the flags
    reg w_hlt;      // ... which is HLT
    reg stop;       // HLT has passed through EX: fetch is stopped for good
    reg halted_r;   // HLT has retired

    // ---- EX-stage instruction classes ----
    wire is_alu    = (opcode >= OP_ADD) && (opcode <= OP_CMP);
    wire writes_rf = (opcode == OP_LDI) || (opcode == OP_LD) ||
                     ((opcode >= OP_ADD) && (opcode <= OP_SHR)) ||
                     (opcode == OP_IO);

    reg cond_true;
    always @(*) begin
        case (cond)
            3'b000:  cond_true =  flags[3];   // BEQ  Z
            3'b001:  cond_true = ~flags[3];   // BNE
            3'b010:  cond_true =  flags[1];   // BCS  C
            3'b011:  cond_true = ~flags[1];   // BCC
            3'b100:  cond_true =  flags[2];   // BMI  N
            3'b101:  cond_true = ~flags[2];   // BPL
            3'b110:  cond_true =  flags[0];   // BVS  V
            default: cond_true = ~flags[0];   // BVC
        endcase
    end

    wire ex_io   = v_x && (opcode == OP_IO);
    wire ex_hlt  = v_x && (opcode == OP_HLT);
    wire stall   = ex_io && !io_ready;                       // I/O wait
    wire take    = v_x && ((opcode == OP_JMP) || ((opcode == OP_BCC) && cond_true));
    wire ex_done = v_x && !stall;                            // EX instruction moves to WB

    // ---- pipeline state update ----
    always @(posedge clk) begin
        if (!rst_n) begin
            v_x      <= 1'b0;
            v_w      <= 1'b0;
            w_rf     <= 1'b0;
            w_fl     <= 1'b0;
            w_hlt    <= 1'b0;
            stop     <= 1'b0;
            halted_r <= 1'b0;
        end else begin
            // EX -> WB (a stall sends a bubble down to WB)
            v_w   <= ex_done;
            w_rf  <= ex_done && writes_rf;
            w_fl  <= ex_done && is_alu;
            w_hlt <= ex_done && (opcode == OP_HLT);
            // IF -> EX: hold on a stall; squash behind a redirect or HLT
            if (!stall)
                v_x <= !(take || ex_hlt || stop);
            stop     <= stop || ex_hlt;
            halted_r <= halted_r || (v_w && w_hlt);
        end
    end

    // ---- control outputs ----
    always @(*) begin
        // IF
        pc_en    = !stall && !stop;
        pc_load  = take || ex_hlt;
        // EX
        mem_we   = v_x && (opcode == OP_ST);
        io_rd    = ex_io;          // both raised; dsd8_cpu qualifies with io_dir
        io_wr    = ex_io;
        case (opcode)
            OP_LD:   wb_sel = 2'd1;
            OP_LDI:  wb_sel = 2'd2;
            OP_IO:   wb_sel = 2'd3;
            default: wb_sel = 2'd0;
        endcase
        // WB
        rf_we    = w_rf;
        flags_we = w_fl;
        retire   = v_w;
        halted   = halted_r;
    end

endmodule
