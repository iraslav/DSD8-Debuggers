// tb_flags_reg.v -- self-checking testbench for flags_reg
//
// Checks: reset -> 0000; update only when flags_we = 1; hold otherwise;
// every one of the 16 flag patterns can be written and read back;
// 2,000 random cycles against a model.

`timescale 1ns/1ps

module tb_flags_reg;

    reg        clk, rst_n, flags_we;
    reg  [3:0] flags_in;
    wire [3:0] flags_out;

    flags_reg dut (.clk(clk), .rst_n(rst_n), .flags_we(flags_we),
                   .flags_in(flags_in), .flags_out(flags_out));

    initial clk = 0;
    always #5 clk = ~clk;

    integer errors, i, seed;
    reg [3:0] model;

    task step_check;
        input r, we;
        input [3:0] fi;
        begin
            @(negedge clk);
            rst_n = r; flags_we = we; flags_in = fi;
            if (!r)      model = 4'b0000;
            else if (we) model = fi;
            @(posedge clk); #1;
            if (flags_out !== model) begin
                errors = errors + 1;
                if (errors <= 20) $display("  MISMATCH rst_n=%b we=%b in=%b : out=%b exp %b",
                                           r, we, fi, flags_out, model);
            end
        end
    endtask

    initial begin
        errors = 0; seed = 7; model = 0;
        rst_n = 0; flags_we = 0; flags_in = 0;
        step_check(0, 1, 4'b1111);           // reset wins
        step_check(1, 0, 4'b1111);           // no we: hold 0000
        for (i = 0; i < 16; i = i + 1) begin
            step_check(1, 1, i[3:0]);        // write pattern
            step_check(1, 0, ~i[3:0]);       // hold it
        end
        for (i = 0; i < 2000; i = i + 1)
            step_check(($random(seed) % 40) != 0, $random(seed), $random(seed));

        if (errors == 0) $display("TESTBENCH: PASS");
        else             $display("TESTBENCH: FAIL (%0d errors)", errors);
        $finish;
    end

endmodule
