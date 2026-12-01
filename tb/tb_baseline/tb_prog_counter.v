// tb_prog_counter.v -- self-checking testbench for prog_counter (R6-R7)
//
// Checks: synchronous reset to 0x000 (and reset wins over pc_en);
// hold when pc_en = 0 (even if pc_load = 1); increment; wrap
// 0x1FF -> 0x000; load of branch_addr; pc_load ignored without pc_en;
// 3,000 random cycles against a model.

`timescale 1ns/1ps

module tb_prog_counter;

    reg        clk, rst_n, pc_en, pc_load;
    reg  [8:0] branch_addr;
    wire [8:0] pc;

    prog_counter dut (.clk(clk), .rst_n(rst_n), .pc_en(pc_en), .pc_load(pc_load),
                      .branch_addr(branch_addr), .pc(pc));

    initial clk = 0;
    always #5 clk = ~clk;

    integer errors, i, seed;
    reg [8:0] model;

    task step_check;   // apply inputs at negedge, check after next posedge
        input r, en, ld;
        input [8:0] ba;
        begin
            @(negedge clk);
            rst_n = r; pc_en = en; pc_load = ld; branch_addr = ba;
            if (!r)       model = 9'h000;
            else if (en)  model = ld ? ba : model + 9'd1;
            @(posedge clk); #1;
            if (pc !== model) begin
                errors = errors + 1;
                if (errors <= 20) $display("  MISMATCH rst_n=%b en=%b ld=%b ba=%03h : pc=%03h exp %03h",
                                           r, en, ld, ba, pc, model);
            end
        end
    endtask

    initial begin
        errors = 0; seed = 99; model = 0;
        rst_n = 0; pc_en = 0; pc_load = 0; branch_addr = 0;
        step_check(0, 1, 1, 9'h155);    // reset wins over pc_en / pc_load
        step_check(1, 0, 0, 9'h000);    // hold
        step_check(1, 1, 0, 9'h000);    // 000 -> 001
        step_check(1, 1, 0, 9'h000);    // 001 -> 002
        step_check(1, 0, 1, 9'h1AB);    // pc_load without pc_en: hold
        step_check(1, 1, 1, 9'h1FE);    // load 1FE
        step_check(1, 1, 0, 9'h000);    // 1FF
        step_check(1, 1, 0, 9'h000);    // wrap -> 000
        step_check(1, 1, 1, 9'h1FF);    // load 1FF
        step_check(1, 1, 1, 9'h000);    // load 000
        for (i = 0; i < 3000; i = i + 1)
            step_check(($random(seed) % 50) != 0, $random(seed), $random(seed), $random(seed));

        if (errors == 0) $display("TESTBENCH: PASS");
        else             $display("TESTBENCH: FAIL (%0d errors)", errors);
        $finish;
    end

endmodule
