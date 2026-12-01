// prog_counter.v -- the 9-bit PC and its next-address selection
// Owner: member A
// Spec: Section 5.3. Port list is FROZEN.
//
//   - reset is synchronous and active-low; on reset, pc = 0x000
//   - when pc_en is high: pc <= pc_load ? branch_addr : pc + 1
//   - the increment wraps within the 9-bit address range (0x1FF -> 0x000)
//   - when pc_en is low, pc holds its value (this is how HLT freezes it
//     and how the multi-cycle FSM keeps PC on the current instruction
//     for all of its cycles -- imem_data then acts as the IR)

module prog_counter (
    input  wire       clk,
    input  wire       rst_n,
    input  wire       pc_en,        // advance or load this cycle
    input  wire       pc_load,      // 1 = load branch_addr, 0 = increment
    input  wire [8:0] branch_addr,
    output reg  [8:0] pc
);

    always @(posedge clk) begin
        if (!rst_n) begin
            pc <= 9'h000;
        end else if (pc_en) begin
            pc <= pc_load ? branch_addr : (pc + 9'd1);   // 9-bit add wraps naturally
        end
        // else: hold
    end

endmodule
