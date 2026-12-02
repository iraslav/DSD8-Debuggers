// flags_reg.v -- the architectural Z, N, C, V registers
// Owner: member B
// Spec: Section 5.8. Port list is FROZEN. Updated only by the eight
// flag-setting instructions (ADD, SUB, AND, OR, XOR, SHL, SHR, CMP);
// the control unit raises flags_we only for those. LD/LDI/IN/... leave
// the flags untouched.

module flags_reg (
    input  wire       clk,
    input  wire       rst_n,
    input  wire       flags_we,     // only for the eight flag-setting instructions
    input  wire [3:0] flags_in,     // {Z,N,C,V} from the ALU
    output reg  [3:0] flags_out     // {Z,N,C,V} architectural state
);

    // Reset state: Z = N = C = V = 0 (Section 2.5, R6)
    always @(posedge clk) begin
        if (!rst_n) begin
            flags_out <= 4'b0000;
        end else if (flags_we) begin
            flags_out <= flags_in;
        end
    end

endmodule
