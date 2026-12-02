// io_bus.v -- port address decode and the io_ready handshake
// Owner: member C
// Spec: Section 7. CPU-facing side frozen by Section 7.1.
//
// Port map (Section 7.2), as decoded here:
//   0x00 SWITCHES   read          -> switches
//   0x01 BUTTONS    read          -> {3'b000, buttons}
//   0x02 LEDS       write         -> leds register
//   0x10 SEG_VALUE  write         -> seg_value register
//   0x11 SEG_ENABLE write         -> seg_enable register
//   0x03-0x1F (other)             -> reads 0x00, writes discarded
//   0x20 and above                -> forwarded to the peripheral side
//                                    (UART 0x20-0x22, TIMER 0x30-0x31,
//                                     SLOW_ECHO 0x40, unmapped >= 0x41)
//
// Handshake (R19-R21): every local port (0x00-0x1F) is ready in the
// same cycle, so io_ready = 1 immediately. For forwarded ports
// io_ready follows periph_ready, which may stay low for several cycles
// (SLOW_ECHO: 0-7). The CPU holds io_rd/io_wr, io_port and io_wdata
// stable until io_ready = 1. Local write registers update only at the
// edge on which the CPU commits (io_wr = 1 and the port is ready), so
// no state changes while waiting. Reads of the LED / seven-segment
// registers return 0x00, exactly as the golden model does.

module io_bus (
    input  wire        clk,
    input  wire        rst_n,

    // ---- CPU-facing side: matches dsd8_cpu's io_* ports exactly ----
    input  wire [7:0]  io_port,
    input  wire [7:0]  io_wdata,
    output wire [7:0]  io_rdata,
    input  wire        io_rd,
    input  wire        io_wr,
    output wire        io_ready,

    // ---- board-facing side (Section 7.2 standard port map) ----
    input  wire [7:0]  switches,     // port 0x00
    input  wire [4:0]  buttons,      // port 0x01
    output reg  [7:0]  leds,         // port 0x02
    output reg  [7:0]  seg_value,    // port 0x10
    output reg  [7:0]  seg_enable,   // port 0x11

    // ---- forwarded to sim/peripherals.v for UART / timer / SLOW_ECHO ----
    output wire [7:0]  periph_port,
    output wire [7:0]  periph_wdata,
    input  wire [7:0]  periph_rdata,
    output wire        periph_rd,
    output wire        periph_wr,
    input  wire        periph_ready
);

    wire is_local = (io_port < 8'h20);

    // ---- forwarding to the peripheral side ----
    assign periph_port  = io_port;
    assign periph_wdata = io_wdata;
    assign periph_rd    = io_rd & ~is_local;
    assign periph_wr    = io_wr & ~is_local;

    // ---- ready: local ports never stall; peripherals may ----
    assign io_ready = is_local ? 1'b1 : periph_ready;

    // ---- read data mux ----
    reg [7:0] rdata_r;
    always @(*) begin
        case (io_port)
            8'h00:   rdata_r = switches;
            8'h01:   rdata_r = {3'b000, buttons};
            default: rdata_r = is_local ? 8'h00 : periph_rdata;
        endcase
    end
    assign io_rdata = rdata_r;

    // ---- local write registers ----
    always @(posedge clk) begin
        if (!rst_n) begin
            leds       <= 8'h00;
            seg_value  <= 8'h00;
            seg_enable <= 8'h00;
        end else if (io_wr) begin   // local ports are always ready
            case (io_port)
                8'h02:   leds       <= io_wdata;
                8'h10:   seg_value  <= io_wdata;
                8'h11:   seg_enable <= io_wdata;
                default: ;          // other ports: not local / discarded
            endcase
        end
    end

endmodule
