// tb_io_bus.v -- self-checking testbench for io_bus (Section 7, R19-R21)
//
// Checks: SWITCHES / BUTTONS reads; LEDS / SEG_VALUE / SEG_ENABLE
// writes commit only with io_wr and only to the addressed register;
// local ports are ready immediately and never forward a request; other
// local ports (0x03-0x1F) read 0x00 and discard writes; every port
// >= 0x20 is forwarded (rd/wr, port, wdata) and io_ready / io_rdata
// follow the peripheral, so a slow peripheral stalls the CPU; reset
// clears the output registers.

`timescale 1ns/1ps

module tb_io_bus;

    reg        clk, rst_n, io_rd, io_wr, periph_ready;
    reg  [7:0] io_port, io_wdata, switches, periph_rdata;
    reg  [4:0] buttons;
    wire [7:0] io_rdata, leds, seg_value, seg_enable, periph_port, periph_wdata;
    wire       io_ready, periph_rd, periph_wr;

    io_bus dut (
        .clk(clk), .rst_n(rst_n), .io_port(io_port), .io_wdata(io_wdata), .io_rdata(io_rdata),
        .io_rd(io_rd), .io_wr(io_wr), .io_ready(io_ready), .switches(switches), .buttons(buttons),
        .leds(leds), .seg_value(seg_value), .seg_enable(seg_enable), .periph_port(periph_port),
        .periph_wdata(periph_wdata), .periph_rdata(periph_rdata), .periph_rd(periph_rd),
        .periph_wr(periph_wr), .periph_ready(periph_ready)
    );

    initial clk = 0;
    always #5 clk = ~clk;

    integer errors, p;

    task fail;
        input [8*40-1:0] msg;
        begin
            errors = errors + 1;
            if (errors <= 25) $display("  FAIL port=%02h: %0s", io_port, msg);
        end
    endtask

    task write_port;
        input [7:0] p_;
        input [7:0] d;
        begin
            @(negedge clk); io_port = p_; io_wdata = d; io_wr = 1; io_rd = 0;
            @(negedge clk); io_wr = 0;
        end
    endtask

    initial begin
        errors = 0;
        rst_n = 0; io_rd = 0; io_wr = 0; io_port = 0; io_wdata = 0;
        switches = 8'h3C; buttons = 5'b10110; periph_rdata = 8'h77; periph_ready = 0;
        @(negedge clk); @(negedge clk); rst_n = 1;

        if (leds !== 0 || seg_value !== 0 || seg_enable !== 0) fail("reset values");

        // reads of local ports
        io_rd = 1;
        io_port = 8'h00; #1; if (io_rdata !== 8'h3C || io_ready !== 1) fail("SWITCHES read");
        if (periph_rd !== 0) fail("local read forwarded");
        io_port = 8'h01; #1; if (io_rdata !== 8'h16) fail("BUTTONS read");
        io_port = 8'h02; #1; if (io_rdata !== 8'h00) fail("LEDS reads as 00");
        for (p = 3; p < 32; p = p + 1) begin
            io_port = p; #1;
            if (io_rdata !== 8'h00 || io_ready !== 1'b1 || periph_rd !== 1'b0) fail("unmapped local");
        end
        io_rd = 0;

        // writes
        write_port(8'h02, 8'hA5); if (leds !== 8'hA5) fail("LEDS write");
        write_port(8'h10, 8'h5B); if (seg_value !== 8'h5B) fail("SEG_VALUE write");
        write_port(8'h11, 8'h03); if (seg_enable !== 8'h03) fail("SEG_ENABLE write");
        write_port(8'h03, 8'hFF);
        if (leds !== 8'hA5 || seg_value !== 8'h5B || seg_enable !== 8'h03) fail("write to 0x03 leaked");
        // io_rd (not io_wr) must not write
        @(negedge clk); io_port = 8'h02; io_wdata = 8'h00; io_rd = 1;
        @(negedge clk); io_rd = 0;
        if (leds !== 8'hA5) fail("read changed LEDS");

        // forwarded ports: ready follows the peripheral
        for (p = 32; p < 256; p = p + 17) begin
            io_port = p; io_wdata = p ^ 8'hFF; io_wr = 1; periph_ready = 0; #1;
            if (periph_wr !== 1 || periph_rd !== 0) fail("write not forwarded");
            if (periph_port !== p || periph_wdata !== (p ^ 8'hFF)) fail("port/wdata not forwarded");
            if (io_ready !== 0) fail("ready while peripheral busy");
            periph_ready = 1; #1;
            if (io_ready !== 1) fail("ready not passed through");
            io_wr = 0; io_rd = 1; #1;
            if (periph_rd !== 1 || periph_wr !== 0) fail("read not forwarded");
            if (io_rdata !== 8'h77) fail("periph rdata not returned");
            io_rd = 0;
        end
        if (leds !== 8'hA5) fail("peripheral write leaked into LEDS");

        // reset clears registers
        @(negedge clk); rst_n = 0; @(negedge clk); rst_n = 1;
        if (leds !== 0 || seg_value !== 0 || seg_enable !== 0) fail("reset clear");

        if (errors == 0) $display("TESTBENCH: PASS");
        else             $display("TESTBENCH: FAIL (%0d errors)", errors);
        $finish;
    end

endmodule
