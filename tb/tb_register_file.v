// tb_register_file.v -- self-checking testbench for register_file (R14)
//
// Checks: reset clears all 8 registers; every register written and read
// back on both ports; we=0 never writes; a same-cycle write+read of the
// same register returns the OLD value (no write-through); both read
// ports are independent; 5,000 random operations against a shadow model;
// a reset in the middle of operation clears everything again.

`timescale 1ns/1ps

module tb_register_file;

    reg        clk, rst_n, we;
    reg  [2:0] ra1, ra2, wa;
    reg  [7:0] wd;
    wire [7:0] rd1, rd2;

    register_file dut (
        .clk(clk), .rst_n(rst_n), .ra1(ra1), .ra2(ra2), .rd1(rd1), .rd2(rd2),
        .we(we), .wa(wa), .wd(wd)
    );

    initial clk = 0;
    always #5 clk = ~clk;

    reg [7:0] shadow [0:7];
    integer errors, i, seed;

    task expect_eq;
        input [7:0] got, exp;
        input [8*24-1:0] what;
        begin
            if (got !== exp) begin
                errors = errors + 1;
                if (errors <= 20) $display("  MISMATCH %0s: got %02h exp %02h (t=%0t)", what, got, exp, $time);
            end
        end
    endtask

    task do_reset;
        begin
            @(negedge clk); rst_n = 0; we = 0;
            @(negedge clk); rst_n = 1;
            for (i = 0; i < 8; i = i + 1) shadow[i] = 8'h00;
        end
    endtask

    initial begin
        errors = 0; seed = 1234;
        rst_n = 0; we = 0; ra1 = 0; ra2 = 0; wa = 0; wd = 0;
        // pre-load garbage, then reset must clear it
        @(negedge clk); rst_n = 1;
        for (i = 0; i < 8; i = i + 1) begin
            @(negedge clk); we = 1; wa = i; wd = 8'hC0 + i;
        end
        @(negedge clk); we = 0;
        do_reset;
        for (i = 0; i < 8; i = i + 1) begin
            ra1 = i; ra2 = 7 - i; #1;
            expect_eq(rd1, 8'h00, "reset clears (port1)");
            expect_eq(rd2, 8'h00, "reset clears (port2)");
        end

        // write each register a distinct value, read on both ports
        for (i = 0; i < 8; i = i + 1) begin
            @(negedge clk); we = 1; wa = i; wd = 8'h11 * (i + 1); shadow[i] = 8'h11 * (i + 1);
        end
        @(negedge clk); we = 0;
        for (i = 0; i < 8; i = i + 1) begin
            ra1 = i; ra2 = i; #1;
            expect_eq(rd1, shadow[i], "write/read port1");
            expect_eq(rd2, shadow[i], "write/read port2");
        end

        // we = 0 must not write
        @(negedge clk); we = 0; wa = 3; wd = 8'hEE;
        @(negedge clk); ra1 = 3; #1;
        expect_eq(rd1, shadow[3], "we=0 no write");

        // same-cycle write + read returns OLD value, new value next cycle
        @(negedge clk); we = 1; wa = 5; wd = 8'h5A; ra1 = 5; ra2 = 5; #1;
        expect_eq(rd1, shadow[5], "read-during-write old (p1)");
        expect_eq(rd2, shadow[5], "read-during-write old (p2)");
        shadow[5] = 8'h5A;
        @(negedge clk); we = 0; #1;
        expect_eq(rd1, 8'h5A, "new value next cycle");

        // random operations vs shadow
        for (i = 0; i < 5000; i = i + 1) begin
            @(negedge clk);
            ra1 = $random(seed); ra2 = $random(seed);
            #1;
            expect_eq(rd1, shadow[ra1], "random port1");
            expect_eq(rd2, shadow[ra2], "random port2");
            we = $random(seed); wa = $random(seed); wd = $random(seed);
            @(posedge clk); #1;
            if (we) shadow[wa] = wd;
            we = 0;
        end

        // reset in the middle of operation
        do_reset;
        for (i = 0; i < 8; i = i + 1) begin
            ra1 = i; #1; expect_eq(rd1, 8'h00, "mid-run reset clears");
        end

        if (errors == 0) $display("TESTBENCH: PASS");
        else             $display("TESTBENCH: FAIL (%0d errors)", errors);
        $finish;
    end

endmodule
