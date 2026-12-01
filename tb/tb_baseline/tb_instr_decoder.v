// tb_instr_decoder.v -- EXHAUSTIVE self-checking testbench for instr_decoder
//
// Every one of the 65,536 instruction words is applied and all nine
// outputs are checked against an independent arithmetic statement of
// Appendix A (shifts and masks on an integer, not bit slices).

`timescale 1ns/1ps

module tb_instr_decoder;

    reg  [15:0] instr;
    wire [3:0]  opcode;
    wire [2:0]  rd, rs1, rs2, cond;
    wire [7:0]  imm8, port;
    wire [8:0]  addr9;
    wire        io_dir;

    instr_decoder dut (.instr(instr), .opcode(opcode), .rd(rd), .rs1(rs1), .rs2(rs2),
                       .imm8(imm8), .addr9(addr9), .cond(cond), .port(port), .io_dir(io_dir));

    integer w, errors;

    initial begin
        errors = 0;
        for (w = 0; w < 65536; w = w + 1) begin
            instr = w; #1;
            if (opcode !== (w / 4096) % 16  || rd   !== (w / 512) % 8 ||
                rs1    !== (w / 64) % 8     || rs2  !== (w / 8) % 8   ||
                imm8   !== w % 256          || addr9 !== w % 512      ||
                cond   !== (w / 512) % 8    || port !== w % 256       ||
                io_dir !== (w / 256) % 2) begin
                errors = errors + 1;
                if (errors <= 10) $display("  MISMATCH instr=%04h", w);
            end
        end
        // spot-check the guide's worked encodings
        instr = 16'h46C8; #1;   // ADD R3,R3,R1
        if (opcode !== 4'h4 || rd !== 3 || rs1 !== 3 || rs2 !== 1) errors = errors + 1;
        instr = 16'hE702; #1;   // OUT 0x02,R3
        if (opcode !== 4'hE || rd !== 3 || io_dir !== 1 || port !== 8'h02) errors = errors + 1;
        instr = 16'hD611; #1;   // BCC 0x011
        if (opcode !== 4'hD || cond !== 3'b011 || addr9 !== 9'h011) errors = errors + 1;

        $display("checked 65536 instruction words");
        if (errors == 0) $display("TESTBENCH: PASS");
        else             $display("TESTBENCH: FAIL (%0d errors)", errors);
        $finish;
    end

endmodule
