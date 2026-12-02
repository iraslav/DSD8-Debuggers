// tb_alu.v -- self-checking ALU testbench (Section 8.5, R24-R25)
//
// Three phases, all checked against an INDEPENDENT reference model that
// works in signed/unsigned integers (not in the 9-bit two's-complement
// trick the RTL uses), so a misreading of Section 2.3 cannot agree with
// itself:
//   1. directed corner vectors (the R25 operands 0x00 0x01 0x7F 0x80 0xFF
//      crossed with each other, for every ALU op = 8 x 5 x 5 = 200)
//   2. constrained-random: 20,000 operand pairs (>= 10,000 required),
//      operands drawn 40% from the corner set and 60% uniformly, op
//      uniformly from the eight ALU opcodes, fixed seed (reproducible)
//   3. exhaustive: every op x every a x every b = 524,288 vectors
// Coverage evidence (R25) is printed for phase 2: for each op, how many
// times each corner value appeared as operand a and as operand b, and
// how many times each flag was observed both set and clear.

`timescale 1ns/1ps

module tb_alu;

    reg  [7:0] a, b;
    reg  [3:0] op;
    wire [7:0] result;
    wire       flag_z, flag_n, flag_c, flag_v;

    alu dut (
        .a(a), .b(b), .op(op),
        .result(result),
        .flag_z(flag_z), .flag_n(flag_n), .flag_c(flag_c), .flag_v(flag_v)
    );

    integer errors;
    integer vectors;
    integer i, j, k, seed, pick;

    // coverage: index = (op-4)*5 + corner
    integer cov_a [0:39];
    integer cov_b [0:39];
    // flag coverage: index = (op-4)*8 + {z0,z1,n0,n1,c0,c1,v0,v1}
    integer cov_f [0:63];

    reg [7:0] corners [0:4];

    // ---------------- independent reference model ----------------
    reg [7:0] m_r;
    reg       m_z, m_n, m_c, m_v;
    task model;
        input [7:0] ta;
        input [7:0] tb_;
        input [3:0] top;
        integer ua, ub, ur, sa, sb, sr;
        begin
            ua = ta; ub = tb_;
            sa = (ta > 127) ? ua - 256 : ua;
            sb = (tb_ > 127) ? ub - 256 : ub;
            m_c = 1'b0; m_v = 1'b0; m_r = 8'h00;
            case (top)
                4'h4: begin ur = ua + ub; m_r = ur % 256; m_c = (ur > 255);
                            sr = sa + sb; m_v = (sr > 127) || (sr < -128); end
                4'h5, 4'hB: begin ur = ua - ub; m_r = (ur + 256) % 256; m_c = (ua >= ub);
                            sr = sa - sb; m_v = (sr > 127) || (sr < -128); end
                4'h6: m_r = ta & tb_;
                4'h7: m_r = ta | tb_;
                4'h8: m_r = ta ^ tb_;
                4'h9: begin m_r = (ua * 2) % 256; m_c = (ua >= 128); end
                4'hA: begin m_r = ua / 2;         m_c = (ua % 2); end
                default: m_r = 8'h00;
            endcase
            m_z = (m_r == 8'h00);
            m_n = (m_r >= 8'h80);
        end
    endtask

    task check;
        input [7:0] ta;
        input [7:0] tb_;
        input [3:0] top;
        begin
            a = ta; b = tb_; op = top;
            #1;
            model(ta, tb_, top);
            vectors = vectors + 1;
            if (result !== m_r || flag_z !== m_z || flag_n !== m_n ||
                flag_c !== m_c || flag_v !== m_v) begin
                errors = errors + 1;
                if (errors <= 20)
                    $display("  MISMATCH op=%h a=%02h b=%02h : got %02h ZNCV=%b%b%b%b  exp %02h ZNCV=%b%b%b%b",
                             top, ta, tb_, result, flag_z, flag_n, flag_c, flag_v,
                             m_r, m_z, m_n, m_c, m_v);
            end
        end
    endtask

    function [7:0] rand_operand;
        input integer dummy;
        integer r;
        begin
            r = $random(seed);
            if (r < 0) r = -r;
            if ((r % 10) < 4) rand_operand = corners[(r / 10) % 5];
            else              rand_operand = $random(seed);
        end
    endfunction

    function integer corner_idx;
        input [7:0] v;
        begin
            case (v)
                8'h00: corner_idx = 0;
                8'h01: corner_idx = 1;
                8'h7F: corner_idx = 2;
                8'h80: corner_idx = 3;
                8'hFF: corner_idx = 4;
                default: corner_idx = -1;
            endcase
        end
    endfunction

    reg [7:0] ra, rb;
    reg [3:0] rop;
    integer ci;
    integer min_hits;

    initial begin
        errors = 0; vectors = 0; seed = 32'hD5D8_0001;
        corners[0] = 8'h00; corners[1] = 8'h01; corners[2] = 8'h7F;
        corners[3] = 8'h80; corners[4] = 8'hFF;
        for (i = 0; i < 40; i = i + 1) begin cov_a[i] = 0; cov_b[i] = 0; end
        for (i = 0; i < 64; i = i + 1) cov_f[i] = 0;

        // ---- phase 1: directed corner cross product ----
        for (k = 4; k <= 11; k = k + 1)
            for (i = 0; i < 5; i = i + 1)
                for (j = 0; j < 5; j = j + 1)
                    check(corners[i], corners[j], k[3:0]);
        $display("phase 1 (corner x corner, all ops): %0d vectors, %0d errors", vectors, errors);

        // ---- phase 2: constrained random, with coverage ----
        for (i = 0; i < 20000; i = i + 1) begin
            pick = $random(seed); if (pick < 0) pick = -pick;
            rop = 4'h4 + (pick % 8);
            ra  = rand_operand(0);
            rb  = rand_operand(0);
            check(ra, rb, rop);
            ci = corner_idx(ra); if (ci >= 0) cov_a[(rop-4)*5 + ci] = cov_a[(rop-4)*5 + ci] + 1;
            ci = corner_idx(rb); if (ci >= 0) cov_b[(rop-4)*5 + ci] = cov_b[(rop-4)*5 + ci] + 1;
            cov_f[(rop-4)*8 + 0 + flag_z] = cov_f[(rop-4)*8 + 0 + flag_z] + 1;
            cov_f[(rop-4)*8 + 2 + flag_n] = cov_f[(rop-4)*8 + 2 + flag_n] + 1;
            cov_f[(rop-4)*8 + 4 + flag_c] = cov_f[(rop-4)*8 + 4 + flag_c] + 1;
            cov_f[(rop-4)*8 + 6 + flag_v] = cov_f[(rop-4)*8 + 6 + flag_v] + 1;
        end
        $display("phase 2 (constrained random, seed=0x%08h): 20000 pairs, total errors so far %0d", 32'hD5D8_0001, errors);

        // ---- coverage report (R25 evidence) ----
        $display("");
        $display("COVERAGE: corner operand hits in phase 2 (a-side | b-side)");
        $display("  op    00  01  7F  80  FF |  00  01  7F  80  FF");
        min_hits = 1000000;
        for (k = 0; k < 8; k = k + 1) begin
            $display("  %s %3d %3d %3d %3d %3d | %3d %3d %3d %3d %3d",
                     (k==0)?"ADD":(k==1)?"SUB":(k==2)?"AND":(k==3)?"OR ":(k==4)?"XOR":(k==5)?"SHL":(k==6)?"SHR":"CMP",
                     cov_a[k*5+0], cov_a[k*5+1], cov_a[k*5+2], cov_a[k*5+3], cov_a[k*5+4],
                     cov_b[k*5+0], cov_b[k*5+1], cov_b[k*5+2], cov_b[k*5+3], cov_b[k*5+4]);
            for (j = 0; j < 5; j = j + 1) begin
                if (cov_a[k*5+j] < min_hits) min_hits = cov_a[k*5+j];
                if (cov_b[k*5+j] < min_hits) min_hits = cov_b[k*5+j];
            end
        end
        $display("  minimum hits in any corner bin: %0d", min_hits);
        if (min_hits == 0) begin
            $display("  COVERAGE HOLE: a corner bin was never hit");
            errors = errors + 1;
        end

        $display("");
        $display("COVERAGE: flag observations in phase 2 (clear/set)");
        $display("  op       Z0    Z1    N0    N1    C0    C1    V0    V1");
        for (k = 0; k < 8; k = k + 1)
            $display("  %s  %5d %5d %5d %5d %5d %5d %5d %5d",
                     (k==0)?"ADD":(k==1)?"SUB":(k==2)?"AND":(k==3)?"OR ":(k==4)?"XOR":(k==5)?"SHL":(k==6)?"SHR":"CMP",
                     cov_f[k*8+0], cov_f[k*8+1], cov_f[k*8+2], cov_f[k*8+3],
                     cov_f[k*8+4], cov_f[k*8+5], cov_f[k*8+6], cov_f[k*8+7]);
        // flags that MUST be reachable: Z both ways and N=0 for all ops,
        // N=1 for all ops except SHR;
        // C both ways for ADD SUB SHL SHR CMP; V both ways for ADD SUB CMP
        for (k = 0; k < 8; k = k + 1) begin
            if (cov_f[k*8+0]==0 || cov_f[k*8+1]==0 || cov_f[k*8+2]==0) begin
                $display("  COVERAGE HOLE: Z/N not seen both ways for op index %0d", k); errors = errors + 1;
            end
            // N=1 must be reachable for every op EXCEPT SHR, where it is
            // impossible (logical shift puts 0 in bit 7) and must never occur
            if (k != 6 && cov_f[k*8+3]==0) begin
                $display("  COVERAGE HOLE: N=1 never seen for op index %0d", k); errors = errors + 1;
            end
            if (k == 6 && cov_f[k*8+3]!=0) begin
                $display("  ERROR: SHR produced N=1 (arithmetic shift?)"); errors = errors + 1;
            end
            if ((k==0||k==1||k==5||k==6||k==7) && (cov_f[k*8+4]==0 || cov_f[k*8+5]==0)) begin
                $display("  COVERAGE HOLE: C not seen both ways for op index %0d", k); errors = errors + 1;
            end
            if ((k==0||k==1||k==7) && (cov_f[k*8+6]==0 || cov_f[k*8+7]==0)) begin
                $display("  COVERAGE HOLE: V not seen both ways for op index %0d", k); errors = errors + 1;
            end
        end
        $display("");

        // ---- phase 3: exhaustive ----
        for (k = 4; k <= 11; k = k + 1)
            for (i = 0; i < 256; i = i + 1)
                for (j = 0; j < 256; j = j + 1)
                    check(i[7:0], j[7:0], k[3:0]);
        $display("phase 3 (exhaustive 8 x 256 x 256): done, total vectors %0d", vectors);

        // ---- non-ALU opcodes must not drive X ----
        for (k = 0; k < 16; k = k + 1) begin
            a = 8'hA5; b = 8'h5A; op = k[3:0]; #1;
            if (^{result, flag_z, flag_n, flag_c, flag_v} === 1'bx) begin
                $display("  X on outputs for op=%h", k); errors = errors + 1;
            end
        end

        if (errors == 0) $display("TESTBENCH: PASS");
        else             $display("TESTBENCH: FAIL (%0d errors)", errors);
        $finish;
    end

endmodule
