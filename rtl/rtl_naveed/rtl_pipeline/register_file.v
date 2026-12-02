// register_file.v -- 8 x 8 registers, two read ports, one write port
// Owner: member B
// Spec: Section 5.6. Port list is FROZEN.
//
// R14:
//   - all eight registers clear to 0x00 on (synchronous) reset
//   - reads are combinational
//   - a same-cycle write and read of one register returns the OLD value;
//     the new value is visible from the next cycle (no write-through
//     forwarding -- the reference does not have it)

module register_file (
    input  wire       clk,
    input  wire       rst_n,
    input  wire [2:0] ra1,     // read address 1
    input  wire [2:0] ra2,     // read address 2
    output wire [7:0] rd1,     // combinational read data 1
    output wire [7:0] rd2,     // combinational read data 2
    input  wire       we,      // write enable
    input  wire [2:0] wa,      // write address
    input  wire [7:0] wd       // write data
);

    reg [7:0] regs [0:7];
    integer i;

    always @(posedge clk) begin
        if (!rst_n) begin
            for (i = 0; i < 8; i = i + 1) begin
                regs[i] <= 8'h00;
            end
        end else if (we) begin
            regs[wa] <= wd;
        end
    end

    assign rd1 = regs[ra1];
    assign rd2 = regs[ra2];

endmodule
