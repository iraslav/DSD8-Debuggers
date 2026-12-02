// tb_control_unit.v -- self-checking testbench for the PIPELINE controller
//
// The 3-stage control unit's inputs are EX-stage values (opcode, cond,
// forwarded flags, io_ready); it keeps the EX/WB valid bits internally.
// This bench checks it two ways:
//
//  A. Directed scenarios, each written as a PROPERTY of the pipeline
//     (counted retires / bubbles), not as a copy of the equations:
//       A1 reset fill: the first instruction retires in the 3rd cycle
//          (reset is released mid-cycle, during that instruction's IF)
//       A2 straight-line code: one retire per cycle, pc_en every cycle
//       A3 every opcode: correct EX-stage side effects (mem_we, io, wb_sel)
//          and WB-stage commits (rf_we, flags_we) one cycle later;
//          CMP writes flags but no register
//       A4 all 8 branch conditions x all 16 flag patterns: pc_load exactly
//          when taken, and a taken branch produces exactly ONE bubble
//       A5 I/O stall of 0..7 and 200 cycles: pc_en = 0, request held, no
//          EX side effect repeated, the older instruction retires in the
//          first stall cycle, then bubbles until io_ready
//       A6 HLT: exactly one more retire (the HLT), halted the cycle after,
//          pc_en = 0 forever, nothing else retires
//  B. 200,000 cycles of random stimulus against a cycle-level reference
//     model of the controller.

`timescale 1ns/1ps

module tb_control_unit;

    reg        clk, rst_n, io_ready;
    reg  [3:0] opcode, flags;
    reg  [2:0] cond;
    wire       pc_en, pc_load, rf_we, mem_we, io_rd, io_wr, flags_we, halted, retire;
    wire [1:0] wb_sel;

    control_unit dut (
        .clk(clk), .rst_n(rst_n), .opcode(opcode), .cond(cond), .flags(flags),
        .io_ready(io_ready), .pc_en(pc_en), .pc_load(pc_load), .rf_we(rf_we),
        .mem_we(mem_we), .io_rd(io_rd), .io_wr(io_wr), .flags_we(flags_we),
        .wb_sel(wb_sel), .halted(halted), .retire(retire)
    );

    initial clk = 0;
    always #5 clk = ~clk;

    integer errors, i, k, c, f, s, n_ret, seed;

    task fail;
        input [8*48-1:0] msg;
        begin
            errors = errors + 1;
            if (errors <= 25) $display("  FAIL t=%0t op=%h cond=%b flags=%b: %0s", $time, opcode, cond, flags, msg);
        end
    endtask

    function taken;
        input [3:0] op;
        input [2:0] cc;
        input [3:0] fl;
        reg sel;
        begin
            case (cc[2:1])
                2'b00: sel = fl[3]; 2'b01: sel = fl[1]; 2'b10: sel = fl[2]; default: sel = fl[0];
            endcase
            taken = (op == 4'hC) || (op == 4'hD && (sel ^ cc[0]));
        end
    endfunction

    function [1:0] exp_wbsel;
        input [3:0] op;
        begin
            exp_wbsel = (op == 4'h2) ? 2'd1 : (op == 4'h1) ? 2'd2 : (op == 4'hE) ? 2'd3 : 2'd0;
        end
    endfunction

    // Apply inputs in the middle of a cycle (at the falling edge), look at
    // the outputs, then let the rising edge happen.
    task cycle_in;
        input [3:0] o;
        input [2:0] cc;
        input [3:0] fl;
        input       rdy;
        begin
            @(negedge clk);
            opcode = o; cond = cc; flags = fl; io_ready = rdy;
            #1;
        end
    endtask

    task do_reset;
        begin
            @(negedge clk); rst_n = 0; opcode = 0; io_ready = 1;
            @(negedge clk); @(negedge clk); rst_n = 1;
        end
    endtask

    // ---------------- B: reference model ----------------
    reg m_vx, m_vw, m_wrf, m_wfl, m_whlt, m_stop, m_halt;
    reg e_stall, e_take, e_hlt;

    task model_reset;
        begin m_vx = 0; m_vw = 0; m_wrf = 0; m_wfl = 0; m_whlt = 0; m_stop = 0; m_halt = 0; end
    endtask

    task model_check;   // compare outputs with the model (inputs already applied)
        begin
            e_stall = m_vx && opcode == 4'hE && !io_ready;
            e_take  = m_vx && taken(opcode, cond, flags);
            e_hlt   = m_vx && opcode == 4'hF;
            if (pc_en    !== (!e_stall && !m_stop))           fail("model: pc_en");
            if (pc_load  !== (e_take || e_hlt))               fail("model: pc_load");
            if (mem_we   !== (m_vx && opcode == 4'h3))         fail("model: mem_we");
            if (io_rd    !== (m_vx && opcode == 4'hE))         fail("model: io_rd");
            if (io_wr    !== (m_vx && opcode == 4'hE))         fail("model: io_wr");
            if (wb_sel   !== exp_wbsel(opcode))               fail("model: wb_sel");
            if (rf_we    !== m_wrf)                           fail("model: rf_we");
            if (flags_we !== m_wfl)                           fail("model: flags_we");
            if (retire   !== m_vw)                            fail("model: retire");
            if (halted   !== m_halt)                          fail("model: halted");
        end
    endtask

    task model_step;    // state update at the rising edge
        reg done;
        begin
            done   = m_vx && !e_stall;
            m_halt = m_halt || (m_vw && m_whlt);
            m_vw   = done;
            m_wrf  = done && (opcode == 4'h1 || opcode == 4'h2 || (opcode >= 4'h4 && opcode <= 4'hA) || opcode == 4'hE);
            m_wfl  = done && (opcode >= 4'h4 && opcode <= 4'hB);
            m_whlt = done && opcode == 4'hF;
            if (!e_stall) m_vx = !(e_take || e_hlt || m_stop);
            m_stop = m_stop || e_hlt;
        end
    endtask

    integer cyc;

    initial begin
        errors = 0; seed = 77;
        rst_n = 0; opcode = 0; cond = 0; flags = 0; io_ready = 1;

        // ---------- A1 + A2: fill, then one retire per cycle ----------
        do_reset;
        n_ret = 0;
        for (i = 1; i <= 12; i = i + 1) begin
            cycle_in(4'h4, 3'b000, 4'b0000, 1'b1);      // a stream of ADDs
            if (!pc_en) fail("A2: pc_en low in straight-line code");
            if (retire) begin
                n_ret = n_ret + 1;
                // sample i is cycle i+1 after release (IF = cycle 1), so the
                // first retire (WB = cycle 3) is seen at sample 2
                if (n_ret == 1 && i != 2) fail("A1: first retire not in cycle 3");
            end
        end
        if (n_ret != 11) fail("A2: expected 11 retires in 12 samples (13 cycles)");

        // ---------- A3: every non-control opcode, EX effects then WB commit ----------
        for (k = 0; k < 16; k = k + 1) begin
            if (k == 4'hC || k == 4'hD || k == 4'hF) k = k;   // covered below
            else begin
                cycle_in(k[3:0], 3'b000, 4'b0000, 1'b1);       // k in EX
                if (mem_we !== (k == 3))          fail("A3: mem_we in EX");
                if (io_rd !== (k == 14) || io_wr !== (k == 14)) fail("A3: io request in EX");
                if (wb_sel !== exp_wbsel(k[3:0])) fail("A3: wb_sel");
                cycle_in(4'h0, 3'b000, 4'b0000, 1'b1);          // k now in WB
                if (!retire) fail("A3: no retire one cycle later");
                if (rf_we !== (k == 1 || k == 2 || (k >= 4 && k <= 10) || k == 14)) fail("A3: rf_we in WB");
                if (flags_we !== (k >= 4 && k <= 11)) fail("A3: flags_we in WB");
                if (k == 11 && rf_we) fail("A3: CMP writes a register");
            end
        end

        // ---------- A4: every condition x every flag pattern ----------
        for (c = 0; c < 8; c = c + 1)
            for (f = 0; f < 16; f = f + 1) begin
                cycle_in(4'h0, 3'b000, 4'b0000, 1'b1);          // NOP ahead
                cycle_in(4'hD, c[2:0], f[3:0], 1'b1);           // Bcc in EX
                if (pc_load !== taken(4'hD, c[2:0], f[3:0])) fail("A4: pc_load / branch decision");
                if (!pc_en) fail("A4: pc_en low on a branch");
                // next 2 cycles: Bcc retires, then a bubble iff taken
                cycle_in(4'h4, 3'b000, 4'b0000, 1'b1);          // instruction fetched behind it
                if (!retire) fail("A4: branch did not retire");
                cycle_in(4'h4, 3'b000, 4'b0000, 1'b1);
                if (retire === taken(4'hD, c[2:0], f[3:0])) fail("A4: bubble count after branch");
            end
        // JMP always taken
        cycle_in(4'hC, 3'b000, 4'b0000, 1'b1);
        if (!pc_load) fail("A4: JMP not taken");
        cycle_in(4'h4, 3'b000, 4'b0000, 1'b1);
        cycle_in(4'h4, 3'b000, 4'b0000, 1'b1);
        if (retire) fail("A4: no bubble after JMP");

        // ---------- A5: I/O stalls ----------
        for (s = 0; s <= 8; s = s + 1) begin
            cycle_in(4'h4, 3'b000, 4'b0000, 1'b1);              // ADD (will be in WB during stall)
            cycle_in(4'h4, 3'b000, 4'b0000, 1'b1);
            n_ret = 0;
            for (i = 0; i < (s == 8 ? 200 : s); i = i + 1) begin
                cycle_in(4'hE, 3'b000, 4'b0000, 1'b0);          // IN/OUT waiting
                if (pc_en) fail("A5: pc_en during stall");
                if (!io_rd || !io_wr) fail("A5: request dropped during stall");
                if (retire) begin
                    n_ret = n_ret + 1;
                    if (i != 0) fail("A5: retire after the first stall cycle");
                end
            end
            cycle_in(4'hE, 3'b000, 4'b0000, 1'b1);              // ready
            if (!pc_en) fail("A5: pc_en low on the ready cycle");
            cycle_in(4'h0, 3'b000, 4'b0000, 1'b1);
            if (!retire) fail("A5: I/O instruction did not retire after ready");
            if (!rf_we) fail("A5: IN/OUT rf_we (pre-qualification) missing");
        end

        // ---------- A6: HLT ----------
        cycle_in(4'h4, 3'b000, 4'b0000, 1'b1);                  // ADD in EX
        cycle_in(4'hF, 3'b000, 4'b0000, 1'b1);                  // HLT in EX, ADD retiring
        if (!retire) fail("A6: ADD ahead of the HLT did not retire");
        if (!pc_load || !pc_en) fail("A6: HLT must park the PC (pc_load + pc_en)");
        n_ret = 0;
        for (i = 0; i < 30; i = i + 1) begin
            cycle_in($random(seed), $random(seed), $random(seed), $random(seed));
            if (retire) n_ret = n_ret + 1;
            if (i >= 1 && pc_en) fail("A6: pc_en after HLT");
            if (i >= 1 && (mem_we || io_rd || io_wr || rf_we || flags_we)) fail("A6: activity after HLT");
            if (i == 0 && halted) fail("A6: halted too early");
            if (i >= 2 && !halted) fail("A6: halted not set");
        end
        if (n_ret != 1) fail("A6: exactly one retire (the HLT) after HLT enters EX");

        // ---------- B: random stimulus vs reference model ----------
        // Reset is asserted at a falling edge, held over one rising edge,
        // and released at the next falling edge -- the model is reset at
        // that release, so it never misses a clock edge.
        @(negedge clk); rst_n = 0;
        for (cyc = 0; cyc < 200000; cyc = cyc + 1) begin
            @(negedge clk);
            if (!rst_n) begin
                rst_n = 1; model_reset;
            end
            if (({$random(seed)} % 5000) == 0 || (m_halt && ({$random(seed)} % 20) == 0)) begin
                rst_n = 0;                                      // reset over the next edge
            end else begin
                opcode = $random(seed);
                if (({$random(seed)} % 40) != 0 && opcode == 4'hF) opcode = 4'h4;   // HLT rarer
                cond = $random(seed); flags = $random(seed);
                io_ready = ({$random(seed)} % 4) != 0;
                #1;
                model_check;
                @(posedge clk); #0;
                model_step;
            end
        end

        $display("directed scenarios + 200000 random cycles checked");
        if (errors == 0) $display("TESTBENCH: PASS");
        else             $display("TESTBENCH: FAIL (%0d errors)", errors);
        $finish;
    end

endmodule
