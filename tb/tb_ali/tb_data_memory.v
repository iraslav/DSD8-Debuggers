// tb_data_memory.v -- self-checking testbench for data_memory (R16)
//
// Checks: all 256 bytes read 0x00 (not X) before any write; read is
// combinational; write commits at the clock edge only when we = 1; the
// first (0x00) and last (0xFF) addresses; every address written with a
// distinct value and read back; 5,000 random operations vs a model.

`timescale 1ns/1ps

module tb_data_memory;

    reg        clk, we;
    reg  [7:0] addr, wdata;
    wire [7:0] rdata;

    data_memory dut (.clk(clk), .addr(addr), .we(we), .wdata(wdata), .rdata(rdata));

    initial clk = 0;
    always #5 clk = ~clk;

    reg [7:0] model [0:255];
    integer errors, i, seed;

    task expect_eq;
        input [7:0] got, exp;
        input [8*24-1:0] what;
        begin
            if (got !== exp) begin
                errors = errors + 1;
                if (errors <= 20) $display("  MISMATCH %0s addr=%02h: got %02h exp %02h", what, addr, got, exp);
            end
        end
    endtask

    initial begin
        errors = 0; seed = 4242; we = 0; addr = 0; wdata = 0;
        for (i = 0; i < 256; i = i + 1) model[i] = 8'h00;

        // R16: every never-written byte reads 0x00
        for (i = 0; i < 256; i = i + 1) begin
            addr = i; #1; expect_eq(rdata, 8'h00, "initial zero");
        end

        // write with we=0 must not change anything
        @(negedge clk); addr = 8'h10; wdata = 8'hA5; we = 0;
        @(posedge clk); #1; expect_eq(rdata, 8'h00, "we=0 no write");

        // write then combinational read-back; not visible before the edge
        @(negedge clk); addr = 8'h10; wdata = 8'hA5; we = 1; #1;
        expect_eq(rdata, 8'h00, "old value before edge");
        @(posedge clk); #1; we = 0; model[8'h10] = 8'hA5;
        expect_eq(rdata, 8'hA5, "write then read");

        // first and last addresses
        @(negedge clk); addr = 8'h00; wdata = 8'h3C; we = 1;
        @(negedge clk); addr = 8'hFF; wdata = 8'hFF; we = 1;
        @(negedge clk); we = 0; model[0] = 8'h3C; model[255] = 8'hFF;
        addr = 8'h00; #1; expect_eq(rdata, 8'h3C, "address 00");
        addr = 8'hFF; #1; expect_eq(rdata, 8'hFF, "address FF");

        // every address, distinct value
        for (i = 0; i < 256; i = i + 1) begin
            @(negedge clk); addr = i; wdata = i ^ 8'h5A; we = 1; model[i] = i ^ 8'h5A;
        end
        @(negedge clk); we = 0;
        for (i = 0; i < 256; i = i + 1) begin
            addr = i; #1; expect_eq(rdata, model[i], "all addresses");
        end

        // random
        for (i = 0; i < 5000; i = i + 1) begin
            @(negedge clk);
            addr = $random(seed); #1;
            expect_eq(rdata, model[addr], "random read");
            we = $random(seed); wdata = $random(seed);
            @(posedge clk); #1;
            if (we) model[addr] = wdata;
            we = 0;
        end

        if (errors == 0) $display("TESTBENCH: PASS");
        else             $display("TESTBENCH: FAIL (%0d errors)", errors);
        $finish;
    end

endmodule
