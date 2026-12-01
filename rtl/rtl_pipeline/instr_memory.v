// instr_memory.v -- 512 x 16 read-only memory, loaded by $readmemh
// Owner: member A
// Spec: Section 5.4. Port list is FROZEN.
//
// Design decision: the array is zero-filled BEFORE $readmemh runs, so
// any word past the end of the program image reads as 0x0000 (NOP)
// instead of X. This matches tools/dsd8sim.py ("Unfilled instruction
// memory reads as 0x0000 (NOP), never X") and lets a program that
// deliberately runs to 0x1FF and wraps to 0x000 behave identically in
// RTL and in the golden model.

module instr_memory #(
    parameter IMAGE = "program.hex"
) (
    input  wire       clk,
    input  wire [8:0] addr,
    output wire [15:0] data
);

    reg [15:0] mem [0:511];
    integer k;

    initial begin
        for (k = 0; k < 512; k = k + 1) mem[k] = 16'h0000;
        $readmemh(IMAGE, mem);
    end

    // Section 2.4 (R4): read-only, not writable by any instruction.
    // Combinational read: with the PC held for the whole instruction,
    // `data` is the instruction register.
    assign data = mem[addr];

    // verilator lint_off UNUSEDSIGNAL
    wire unused_clk = clk;
    // verilator lint_on UNUSEDSIGNAL

endmodule
