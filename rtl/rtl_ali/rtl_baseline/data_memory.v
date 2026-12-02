// data_memory.v -- 256 x 8 read/write memory
// Owner: member C
// Spec: Section 5.9. Port list is FROZEN (no rst_n).
//
// R16 (all bytes read 0x00 after reset) -- design decision (a): the
// array is zero-initialised in an initial block. This works in every
// simulator and on FPGA block/distributed RAM that honours init values
// (Xilinx 7-series, Lattice ECP5). Rejected alternative (b): a 256-cycle
// clearing sequence in control_unit -- it would add a state, 256 cycles
// of start-up latency and a mux on addr/wdata for no benefit in either
// target. Limitation (recorded in the report): a second assertion of
// rst_n WITHOUT reloading the bitstream/simulation does not re-clear
// the memory.
//
// Write is synchronous (commits at the rising edge with we = 1); read
// is combinational, so LD sees the byte in the same cycle.

module data_memory (
    input  wire       clk,
    input  wire [7:0] addr,
    input  wire       we,
    input  wire [7:0] wdata,
    output wire [7:0] rdata     // combinational read
);

    reg [7:0] mem [0:255];
    integer k;

    initial begin
        for (k = 0; k < 256; k = k + 1) mem[k] = 8'h00;
    end

    always @(posedge clk) begin
        if (we) mem[addr] <= wdata;
    end

    assign rdata = mem[addr];

endmodule
