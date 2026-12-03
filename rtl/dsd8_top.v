// dsd8_top.v -- system top level (board build, e.g. Basys-3)
// Owner: shared (whole team integrates this together)
// Spec: Section 5.1. Port list is FROZEN -- do not rename or resize.
//
// Instantiates dsd8_cpu + instr_memory + io_bus. The reference UART /
// timer / SLOW_ECHO models in sim/peripherals.v are simulation-only, so
// on the board the peripheral side of io_bus is tied off: every
// forwarded port (>= 0x20) is immediately ready and reads 0x00.
//
// Seven-segment: SEG_VALUE (port 0x10) is shown as two hex digits on
// the two right-hand digits; SEG_ENABLE (port 0x11) bit i enables digit
// i (only bits 1:0 are used). Segments and anodes are active-low.

module dsd8_top (
    input  wire       clk,
    input  wire       rst_n,       // synchronous, active low
    input  wire [7:0] switches,    // board slide switches  -> port 0x00
    input  wire [4:0] buttons,     // {btnU,btnD,btnL,btnR,btnC} -> port 0x01
    output wire [7:0] leds,        // board LEDs             <- port 0x02
    output wire [6:0] seg,         // seven-segment segments <- port 0x10
    output wire [3:0] an,          // seven-segment digit enables
    output wire       halted       // asserted after HLT retires
);

    parameter IMAGE = "program.hex";

    wire [8:0]  imem_addr;
    wire [15:0] imem_data;
    wire [7:0]  io_port, io_wdata, io_rdata;
    wire        io_rd, io_wr, io_ready;
    wire [7:0]  seg_value, seg_enable;
    wire [7:0]  periph_port, periph_wdata;
    wire        periph_rd, periph_wr;

    // trace outputs are unused on the board
    // verilator lint_off UNUSEDSIGNAL
    wire        retire, retire_rf_we, retire_mem_we;
    wire [8:0]  retire_pc;
    wire [15:0] retire_ir;
    wire [2:0]  retire_rf_addr;
    wire [7:0]  retire_rf_data, retire_mem_addr, retire_mem_data;
    wire [3:0]  retire_flags;
    // verilator lint_on UNUSEDSIGNAL

    dsd8_cpu u_cpu (
        .clk             (clk),
        .rst_n           (rst_n),
        .imem_addr       (imem_addr),
        .imem_data       (imem_data),
        .io_port         (io_port),
        .io_wdata        (io_wdata),
        .io_rdata        (io_rdata),
        .io_rd           (io_rd),
        .io_wr           (io_wr),
        .io_ready        (io_ready),
        .halted          (halted),
        .retire          (retire),
        .retire_pc       (retire_pc),
        .retire_ir       (retire_ir),
        .retire_rf_we    (retire_rf_we),
        .retire_rf_addr  (retire_rf_addr),
        .retire_rf_data  (retire_rf_data),
        .retire_mem_we   (retire_mem_we),
        .retire_mem_addr (retire_mem_addr),
        .retire_mem_data (retire_mem_data),
        .retire_flags    (retire_flags)
    );

    instr_memory #(.IMAGE(IMAGE)) u_imem (
        .clk  (clk),
        .addr (imem_addr),
        .data (imem_data)
    );

    io_bus u_io (
        .clk          (clk),
        .rst_n        (rst_n),
        .io_port      (io_port),
        .io_wdata     (io_wdata),
        .io_rdata     (io_rdata),
        .io_rd        (io_rd),
        .io_wr        (io_wr),
        .io_ready     (io_ready),
        .switches     (switches),
        .buttons      (buttons),
        .leds         (leds),
        .seg_value    (seg_value),
        .seg_enable   (seg_enable),
        .periph_port  (periph_port),
        .periph_wdata (periph_wdata),
        .periph_rdata (8'h00),      // board: no UART/timer/SLOW_ECHO models
        .periph_rd    (periph_rd),
        .periph_wr    (periph_wr),
        .periph_ready (1'b1)        // never stall on the board
    );

    // verilator lint_off UNUSEDSIGNAL
    wire [7:0] unused_pp = periph_port;
    wire [7:0] unused_pw = periph_wdata;
    wire       unused_pr = periph_rd;
    wire       unused_pwr = periph_wr;
    // verilator lint_on UNUSEDSIGNAL

    // ---- seven-segment multiplexing (~1.5 kHz digit rate @ 100 MHz) ----
    reg [16:0] refresh;
    always @(posedge clk) begin
        if (!rst_n) refresh <= 17'd0;
        else        refresh <= refresh + 17'd1;
    end
    wire       digit_sel = refresh[16];
    wire [3:0] nibble    = digit_sel ? seg_value[7:4] : seg_value[3:0];
    wire       digit_on  = digit_sel ? seg_enable[1]  : seg_enable[0];

    reg [6:0] seg_r;      // active-low {g,f,e,d,c,b,a}
    always @(*) begin
        case (nibble)
            4'h0: seg_r = 7'b1000000;  4'h1: seg_r = 7'b1111001;
            4'h2: seg_r = 7'b0100100;  4'h3: seg_r = 7'b0110000;
            4'h4: seg_r = 7'b0011001;  4'h5: seg_r = 7'b0010010;
            4'h6: seg_r = 7'b0000010;  4'h7: seg_r = 7'b1111000;
            4'h8: seg_r = 7'b0000000;  4'h9: seg_r = 7'b0010000;
            4'hA: seg_r = 7'b0001000;  4'hB: seg_r = 7'b0000011;
            4'hC: seg_r = 7'b1000110;  4'hD: seg_r = 7'b0100001;
            4'hE: seg_r = 7'b0000110;  default: seg_r = 7'b0001110;
        endcase
    end

    assign seg = digit_on ? seg_r : 7'h7F;
    assign an  = digit_on ? (digit_sel ? 4'b1101 : 4'b1110) : 4'b1111;

    // verilator lint_off UNUSEDSIGNAL
    wire [5:0] unused_seg_en = seg_enable[7:2];
    // verilator lint_on UNUSEDSIGNAL

endmodule
