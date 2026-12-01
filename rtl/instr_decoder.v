// instr_decoder.v -- splits the instruction word into fields
// Owner: member A
// Spec: Section 5.5 / Appendix A. Purely combinational. Port list is FROZEN.
//
// Nine plain bit slices, no case statement and no look at opcode. The
// overlaps are deliberate: rd == cond, imm8 == port, rs1 lies inside
// addr9. The control unit and dsd8_cpu glue choose which field matters.

module instr_decoder (
    input  wire [15:0] instr,
    output wire [3:0]  opcode,   // instr[15:12]
    output wire [2:0]  rd,       // instr[11:9]
    output wire [2:0]  rs1,      // instr[8:6]
    output wire [2:0]  rs2,      // instr[5:3]
    output wire [7:0]  imm8,     // instr[7:0]
    output wire [8:0]  addr9,    // instr[8:0]
    output wire [2:0]  cond,     // instr[11:9]
    output wire [7:0]  port,     // instr[7:0]
    output wire        io_dir    // instr[8]: 0 = IN, 1 = OUT
);

    assign opcode = instr[15:12];
    assign rd     = instr[11:9];
    assign rs1    = instr[8:6];
    assign rs2    = instr[5:3];
    assign imm8   = instr[7:0];
    assign addr9  = instr[8:0];
    assign cond   = instr[11:9];
    assign port   = instr[7:0];
    assign io_dir = instr[8];

    // bits [2:0] are reserved (always 000 from the assembler) and unused
    // verilator lint_off UNUSEDSIGNAL
    wire [2:0] unused_low = instr[2:0];
    // verilator lint_on UNUSEDSIGNAL

endmodule
