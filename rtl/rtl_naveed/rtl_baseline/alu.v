// alu.v -- arithmetic, logic, shifts, and the four flag outputs
// Owner: member B
// Spec: Section 5.7 and Section 2.3. Purely combinational. Port list is
// FROZEN. `op` is the instruction opcode directly (R15).
//
//   op   instr  result              C                         V
//   0x4  ADD    a + b               carry out of bit 7        signed overflow
//   0x5  SUB    a - b               1 = NO borrow (a >= b)    signed overflow
//   0x6  AND    a & b               0                         0
//   0x7  OR     a | b               0                         0
//   0x8  XOR    a ^ b               0                         0
//   0x9  SHL    a << 1              old a[7]                  0
//   0xA  SHR    a >> 1 (logical)    old a[0]                  0
//   0xB  CMP    a - b (discarded)   as SUB                    as SUB
//   Z = (result == 0), N = result[7] for every operation.
//
// SUB/CMP are computed as a + ~b + 1 in 9 bits; bit 8 of that sum is
// exactly the DSD-8 "C = no borrow" convention.

module alu (
    input  wire [7:0] a,
    input  wire [7:0] b,
    input  wire [3:0] op,     // instruction opcode: 0x4 ADD .. 0xB CMP
    output wire [7:0] result,
    output wire       flag_z,
    output wire       flag_n,
    output wire       flag_c,
    output wire       flag_v
);

    reg [7:0] res_r;
    reg       c_r, v_r;

    wire [8:0] sum  = {1'b0, a} + {1'b0, b};
    wire [8:0] diff = {1'b0, a} + {1'b0, ~b} + 9'd1;

    // signed overflow: operands' signs agree (ADD) / differ (SUB) and
    // the result's sign differs from a's
    wire v_add = (a[7] == b[7]) && (sum[7]  != a[7]);
    wire v_sub = (a[7] != b[7]) && (diff[7] != a[7]);

    always @(*) begin
        res_r = 8'h00;
        c_r = 1'b0;
        v_r = 1'b0;
        case (op)
            4'h4: begin res_r = sum[7:0];  c_r = sum[8];  v_r = v_add; end   // ADD
            4'h5: begin res_r = diff[7:0]; c_r = diff[8]; v_r = v_sub; end   // SUB
            4'h6: res_r = a & b;                                         // AND
            4'h7: res_r = a | b;                                         // OR
            4'h8: res_r = a ^ b;                                         // XOR
            4'h9: begin res_r = {a[6:0], 1'b0}; c_r = a[7]; end   // SHL
            4'hA: begin res_r = {1'b0, a[7:1]}; c_r = a[0]; end   // SHR (logical)
            4'hB: begin res_r = diff[7:0]; c_r = diff[8]; v_r = v_sub; end   // CMP
            default: ;   // non-ALU opcodes: outputs unused (flags_we = 0)
        endcase
    end

    assign result = res_r;
    assign flag_c = c_r;
    assign flag_v = v_r;
    assign flag_z = (res_r == 8'h00);
    assign flag_n = res_r[7];

endmodule
