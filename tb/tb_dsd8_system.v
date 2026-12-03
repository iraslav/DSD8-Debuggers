// tb_dsd8_system.v -- system-level self-checking testbench for dsd8_cpu
//
// The unit testbenches check modules in isolation; tb_dsd8.v needs the
// Python golden model to judge its output. This testbench closes the gap
// between the two: it checks the WHOLE core, at unit-test speed, against
// an independent instruction-set model written here in Verilog (a third
// statement of Sections 2-3, after dsd8sim.py and the RTL itself).
//
// On every rising edge with retire = 1 the model executes the instruction
// at its own PC and all ten retire fields are compared. In addition, on
// every cycle, the retire PROTOCOL is checked (guide slide 39):
//   - retire_* never X; rf/mem fields zero when their enable is 0
//   - exactly one retire per instruction, in program order (PC match)
//   - no retire during reset or after HLT (multi-cycle: none during an
//     I/O stall; pipeline: only the OLDER instruction may retire then)
//   - exact timing: multi-cycle (PIPELINE = 0) 3 cycles per instruction;
//     3-stage pipeline (PIPELINE = 1) 1 cycle between retires, +1 after a
//     taken JMP/Bcc (flush), 3 for the first after reset (fill); both
//     plus the I/O stall cycles of the retiring instruction
//   - I/O request, io_port and io_wdata held stable while io_ready = 0
//   - after HLT: halted = 1 and the PC frozen on the HLT for 32 cycles
// Programs:
//   1. five directed programs (embedded below, assembled from
//      tests/conformance by dsd8asm.py)
//   2. 40 random programs of fully random 16-bit words (reserved bits
//      included), constrained only so that JMP/Bcc go forward and HLT is
//      last -- so every program terminates
// I/O: io_bus from rtl/ for ports 0x00-0x1F; every port >= 0x20 is a
// local "slow echo" stub (returns the last byte written to that port,
// io_ready delayed 0-7 cycles at random).
// Reset is applied between programs; data memory is NOT cleared by a
// reset (only at power-up, see rtl/data_memory.v), and the model
// reflects that.

`timescale 1ns/1ps

module tb_dsd8_system;

    // Timing model checked on every retire (all other checks are
    // microarchitecture-independent):
    //   PIPELINE = 1 : 3-stage IF|EX|WB pipeline with full forwarding --
    //                  gap between retires = 1, +1 after a taken JMP/Bcc,
    //                  3 for the first instruction after reset (fill)
    //   PIPELINE = 0 : multi-cycle baseline -- CYCLES_PER_INSTR per instr
    //   both         : + the I/O stall cycles of the retiring instruction
    // CYCLES_PER_INSTR = 0 with PIPELINE = 0 disables the timing check.
    parameter PIPELINE = 1;
    parameter CYCLES_PER_INSTR = 3;

    // ---------------- DUT + environment ----------------
    reg         clk, rst_n;
    wire [8:0]  imem_addr;
    reg  [15:0] rom [0:511];
    wire [15:0] imem_data = rom[imem_addr];
    wire [7:0]  io_port, io_wdata, io_rdata;
    wire        io_rd, io_wr, io_ready;
    reg  [7:0]  switches;
    reg  [4:0]  buttons;
    wire [7:0]  leds, seg_value, seg_enable;
    wire [7:0]  p_port, p_wdata;
    reg  [7:0]  p_rdata;
    wire        p_rd, p_wr;
    reg         p_ready;
    wire        halted, retire;
    wire [8:0]  retire_pc;
    wire [15:0] retire_ir;
    wire        retire_rf_we, retire_mem_we;
    wire [2:0]  retire_rf_addr;
    wire [7:0]  retire_rf_data, retire_mem_addr, retire_mem_data;
    wire [3:0]  retire_flags;

    dsd8_cpu uut (
        .clk(clk), .rst_n(rst_n), .imem_addr(imem_addr), .imem_data(imem_data),
        .io_port(io_port), .io_wdata(io_wdata), .io_rdata(io_rdata),
        .io_rd(io_rd), .io_wr(io_wr), .io_ready(io_ready),
        .halted(halted), .retire(retire), .retire_pc(retire_pc), .retire_ir(retire_ir),
        .retire_rf_we(retire_rf_we), .retire_rf_addr(retire_rf_addr), .retire_rf_data(retire_rf_data),
        .retire_mem_we(retire_mem_we), .retire_mem_addr(retire_mem_addr),
        .retire_mem_data(retire_mem_data), .retire_flags(retire_flags)
    );

    io_bus u_io (
        .clk(clk), .rst_n(rst_n), .io_port(io_port), .io_wdata(io_wdata), .io_rdata(io_rdata),
        .io_rd(io_rd), .io_wr(io_wr), .io_ready(io_ready), .switches(switches), .buttons(buttons),
        .leds(leds), .seg_value(seg_value), .seg_enable(seg_enable),
        .periph_port(p_port), .periph_wdata(p_wdata), .periph_rdata(p_rdata),
        .periph_rd(p_rd), .periph_wr(p_wr), .periph_ready(p_ready)
    );

    initial clk = 1'b0;
    always #5 clk = ~clk;

    integer seed;
    integer errors;
    integer k;

    // ---------------- slow echo stub for ports >= 0x20 ----------------
    reg [7:0] echo [0:255];
    reg       busy;
    reg [2:0] delay;
    always @(*) begin
        p_rdata = echo[p_port];
        p_ready = busy && (delay == 3'd0);
    end
    always @(posedge clk) begin
        if (!rst_n) begin
            busy <= 1'b0; delay <= 3'd0;
        end else if ((p_rd || p_wr) && !busy) begin
            busy <= 1'b1; delay <= $random(seed);
        end else if (busy) begin
            if (delay == 3'd0) begin
                busy <= 1'b0;
                if (p_wr) echo[p_port] <= p_wdata;
            end else delay <= delay - 3'd1;
        end
    end

    // ---------------- independent ISA model ----------------
    reg [7:0]  m_r [0:7];
    reg [7:0]  m_mem [0:255];
    reg [7:0]  m_echo [0:255];
    reg [7:0]  m_leds;
    reg        m_z, m_n, m_c, m_v, m_halted;
    reg [8:0]  m_pc;
    reg        m_taken;     // last executed instruction was a taken JMP/Bcc
    reg        first_ret;   // next retire is the first after reset
    // expected retire fields
    reg        e_rf_we, e_mem_we;
    reg [2:0]  e_rf_addr;
    reg [7:0]  e_rf_data, e_mem_addr, e_mem_data;

    task model_reset;   // registers, flags, PC; NOT data memory / echo
        begin
            for (k = 0; k < 8; k = k + 1) m_r[k] = 8'h00;
            m_z = 0; m_n = 0; m_c = 0; m_v = 0; m_pc = 9'h000; m_halted = 0; m_leds = 8'h00;
        end
    endtask

    function [7:0] m_ioread;
        input [7:0] p;
        begin
            if (p == 8'h00)      m_ioread = switches;
            else if (p == 8'h01) m_ioread = {3'b000, buttons};
            else if (p < 8'h20)  m_ioread = 8'h00;
            else                 m_ioread = m_echo[p];
        end
    endfunction

    task model_step;
        input [15:0] w;
        integer ua, ub, ur, sa, sb, sr;
        reg [3:0] op;
        reg [2:0] fa, fb, fc;
        reg       t;
        reg [7:0] res;
        begin
            op = w[15:12]; fa = w[11:9]; fb = w[8:6]; fc = w[5:3];
            e_rf_we = 0; e_rf_addr = 0; e_rf_data = 0; e_mem_we = 0; e_mem_addr = 0; e_mem_data = 0;
            ua = m_r[fb]; ub = m_r[fc];
            sa = (ua > 127) ? ua - 256 : ua;
            sb = (ub > 127) ? ub - 256 : ub;
            case (op)
                4'h0: ;
                4'h1: begin e_rf_we = 1; e_rf_addr = fa; e_rf_data = w[7:0]; end
                4'h2: begin e_rf_we = 1; e_rf_addr = fa; e_rf_data = m_mem[m_r[fb]]; end
                4'h3: begin e_mem_we = 1; e_mem_addr = m_r[fb]; e_mem_data = m_r[fa]; end
                4'h4, 4'h5, 4'hB: begin
                    if (op == 4'h4) begin ur = ua + ub; m_c = (ur > 255); sr = sa + sb; end
                    else            begin ur = ua - ub; m_c = (ua >= ub); sr = sa - sb; end
                    res = (ur + 512) % 256;
                    m_v = (sr > 127) || (sr < -128);
                    m_z = (res == 0); m_n = res[7];
                    if (op != 4'hB) begin e_rf_we = 1; e_rf_addr = fa; e_rf_data = res; end
                end
                4'h6, 4'h7, 4'h8: begin
                    res = (op == 4'h6) ? (m_r[fb] & m_r[fc]) : (op == 4'h7) ? (m_r[fb] | m_r[fc]) : (m_r[fb] ^ m_r[fc]);
                    m_z = (res == 0); m_n = res[7]; m_c = 0; m_v = 0;
                    e_rf_we = 1; e_rf_addr = fa; e_rf_data = res;
                end
                4'h9: begin res = (ua * 2) % 256; m_c = (ua > 127); m_v = 0; m_z = (res == 0); m_n = res[7];
                            e_rf_we = 1; e_rf_addr = fa; e_rf_data = res; end
                4'hA: begin res = ua / 2; m_c = ua % 2; m_v = 0; m_z = (res == 0); m_n = 0;
                            e_rf_we = 1; e_rf_addr = fa; e_rf_data = res; end
                4'hC: ;
                4'hD: ;
                4'hE: begin
                    if (w[8] == 1'b0) begin e_rf_we = 1; e_rf_addr = fa; e_rf_data = m_ioread(w[7:0]); end
                    else if (w[7:0] == 8'h02) m_leds = m_r[fa];
                    else if (w[7:0] >= 8'h20) m_echo[w[7:0]] = m_r[fa];
                end
                default: m_halted = 1;
            endcase
            // architectural updates
            if (e_rf_we)  m_r[e_rf_addr] = e_rf_data;
            if (e_mem_we) m_mem[e_mem_addr] = e_mem_data;
            // next PC (branch tests the flags BEFORE this instruction: Bcc never changes them)
            case (fa)
                3'd0: t =  m_z;  3'd1: t = ~m_z;  3'd2: t =  m_c;  3'd3: t = ~m_c;
                3'd4: t =  m_n;  3'd5: t = ~m_n;  3'd6: t =  m_v;  default: t = ~m_v;
            endcase
            m_taken = (op == 4'hC) || (op == 4'hD && t);
            if (op == 4'hC || (op == 4'hD && t)) m_pc = w[8:0];
            else if (op != 4'hF)                 m_pc = m_pc + 9'd1;
        end
    endtask

    // ---------------- checkers ----------------
    integer n_retired, cyc_since, stall_cnt, total_cycles, total_stalls, total_retired, exp_gap;
    reg     stall_now;
    reg     prev_req_stall;
    reg [7:0] prev_port, prev_wdata;
    reg     prev_rd, prev_wr;
    reg [8:0] hlt_pc;

    task fail;
        input [8*60-1:0] msg;
        begin
            errors = errors + 1;
            if (errors <= 30)
                $display("  FAIL @%0t (retire #%0d, model pc=%03h): %0s", $time, n_retired, m_pc, msg);
        end
    endtask

    always @(posedge clk) begin
        if (rst_n) begin
            total_cycles = total_cycles + 1;
            cyc_since = cyc_since + 1;
            // ---- I/O stall bookkeeping and request stability ----
            // A stall cycle belongs to the instruction waiting on the bus.
            // In the pipeline an OLDER instruction may retire in that same
            // cycle, so the stall is counted for the NEXT retire then.
            stall_now = (io_rd || io_wr) && !io_ready;
            if (stall_now) begin
                total_stalls = total_stalls + 1;
                if (retire && !PIPELINE) fail("retire during an I/O stall");
            end
            if (stall_now && !retire) stall_cnt = stall_cnt + 1;
            if (prev_req_stall && (io_rd !== prev_rd || io_wr !== prev_wr ||
                                   io_port !== prev_port || (prev_wr && io_wdata !== prev_wdata)))
                fail("I/O request / port / wdata changed while io_ready = 0");
            prev_req_stall = (io_rd || io_wr) && !io_ready;
            prev_rd = io_rd; prev_wr = io_wr; prev_port = io_port; prev_wdata = io_wdata;

            if (retire) begin
                n_retired = n_retired + 1;
                total_retired = total_retired + 1;
                if (m_halted) fail("retire after HLT");
                if (^{retire_pc, retire_ir, retire_rf_we, retire_rf_addr, retire_rf_data,
                      retire_mem_we, retire_mem_addr, retire_mem_data, retire_flags} === 1'bx)
                    fail("X in retire fields");
                if (!retire_rf_we && (retire_rf_addr !== 3'd0 || retire_rf_data !== 8'h00))
                    fail("stale rf fields with rf_we = 0");
                if (!retire_mem_we && (retire_mem_addr !== 8'h00 || retire_mem_data !== 8'h00))
                    fail("stale mem fields with mem_we = 0");
                if (retire_pc !== m_pc) fail("retire_pc != model PC (order / double / missing retire)");
                if (retire_ir !== rom[m_pc]) fail("retire_ir != instruction at model PC");
                if (PIPELINE)
                    exp_gap = (first_ret ? 3 : (m_taken ? 2 : 1)) + stall_cnt;
                else
                    exp_gap = CYCLES_PER_INSTR + stall_cnt;
                if ((PIPELINE || CYCLES_PER_INSTR != 0) && cyc_since !== exp_gap) begin
                    fail("retire timing differs from the timing model");
                    if (errors <= 30) $display("      cycles since last retire=%0d expected=%0d (stall=%0d)",
                                               cyc_since, exp_gap, stall_cnt);
                end
                first_ret = 0;
                cyc_since = 0;
                stall_cnt = (stall_now && PIPELINE) ? 1 : 0;
                model_step(rom[m_pc]);
                if (retire_rf_we !== e_rf_we || retire_rf_addr !== e_rf_addr || retire_rf_data !== e_rf_data)
                    fail("register write fields differ from model");
                if (retire_mem_we !== e_mem_we || retire_mem_addr !== e_mem_addr || retire_mem_data !== e_mem_data)
                    fail("memory write fields differ from model");
                if (retire_flags !== {m_z, m_n, m_c, m_v})
                    fail("flags differ from model");
                if (errors > 0 && errors <= 30 && (retire_rf_data !== e_rf_data || retire_flags !== {m_z, m_n, m_c, m_v}))
                    $display("      ir=%04h got rf=%b/%0d/%02h fl=%b  exp rf=%b/%0d/%02h fl=%b%b%b%b",
                             retire_ir, retire_rf_we, retire_rf_addr, retire_rf_data, retire_flags,
                             e_rf_we, e_rf_addr, e_rf_data, m_z, m_n, m_c, m_v);
            end
        end
    end

    // ---------------- program runner ----------------
    task run_program;
        input [8*24-1:0] name;
        integer guard;
        begin
            // reset (>= 2 cycles)
            @(negedge clk); rst_n = 1'b0;
            @(negedge clk); @(negedge clk);
            model_reset;
            n_retired = 0; cyc_since = 0; stall_cnt = 0; prev_req_stall = 0;
            first_ret = 1; m_taken = 0;
            rst_n = 1'b1;
            guard = 0;
            while (!halted && guard < 40000) begin @(posedge clk); guard = guard + 1; end
            if (!halted) fail("program did not halt");
            if (!m_halted) fail("DUT halted before the model reached HLT");
            if (leds !== m_leds) fail("LEDS differ from model");
            // after HLT: PC frozen on the HLT, no activity
            hlt_pc = imem_addr;
            if (rom[hlt_pc][15:12] !== 4'hF) fail("PC is not on the HLT after halting");
            repeat (32) begin
                @(posedge clk); #1;
                if (!halted) fail("halted dropped");
                if (imem_addr !== hlt_pc) fail("PC moved after HLT");
                if (retire) fail("retire after HLT");
            end
            // final architectural state
            for (k = 0; k < 8; k = k + 1)
                if (uut.u_rf.regs[k] !== m_r[k]) fail("final register state differs from model");
            for (k = 0; k < 256; k = k + 1)
                if (uut.u_dmem.mem[k] !== m_mem[k]) fail("final data memory differs from model");
        end
    endtask

    // random program: any 16-bit word, forward-only control flow, HLT last
    task gen_random;
        input integer len;
        integer a, d;
        reg [15:0] w;
        begin
            for (a = 0; a < 512; a = a + 1) rom[a] = 16'h0000;
            for (a = 0; a < len; a = a + 1) begin
                w = $random(seed);
                if (w[15:12] == 4'hF) w[15:12] = 4'h0;                // no early HLT
                if (w[15:12] == 4'hC || w[15:12] == 4'hD) begin       // forward target
                    d = 1 + ({$random(seed)} % 6);
                    w[8:0] = (a + d < len) ? a + d : len;
                end
                if (w[15:12] == 4'hE) begin                           // interesting ports
                    case ({$random(seed)} % 6)
                        0: w[7:0] = 8'h00; 1: w[7:0] = 8'h01; 2: w[7:0] = 8'h02;
                        3: w[7:0] = 8'h40; 4: w[7:0] = 8'h55; default: w[7:0] = 8'h11;
                    endcase
                end
                rom[a] = w;
            end
            rom[len] = 16'hF000;                                      // HLT
        end
    endtask

    integer p;

    // @@DIRECTED_BEGIN@@
    // ---- directed programs (assembled from tests/conformance/*.asm by dsd8asm.py) ----
    task load_directed;
        input integer which;
        begin
            for (k = 0; k < 512; k = k + 1) rom[k] = 16'h0000;
            case (which)
                0: begin // t14_branches.asm (57 words)
                    rom[0] = 16'h1201;  // LDI R1,1
                    rom[1] = 16'h1402;  // LDI R2,2
                    rom[2] = 16'h1680;  // LDI R3,128
                    rom[3] = 16'h1E00;  // LDI R7,0
                    rom[4] = 16'hB048;  // CMP R1,R1
                    rom[5] = 16'hD236;  // BNE 0x036
                    rom[6] = 16'hD008;  // BEQ 0x008
                    rom[7] = 16'hC036;  // JMP 0x036
                    rom[8] = 16'h4FC8;  // ADD R7,R7,R1
                    rom[9] = 16'h4FC8;  // ADD R7,R7,R1
                    rom[10] = 16'hB050;  // CMP R1,R2
                    rom[11] = 16'hD036;  // BEQ 0x036
                    rom[12] = 16'hD20E;  // BNE 0x00E
                    rom[13] = 16'hC036;  // JMP 0x036
                    rom[14] = 16'h4FC8;  // ADD R7,R7,R1
                    rom[15] = 16'h4FC8;  // ADD R7,R7,R1
                    rom[16] = 16'hB088;  // CMP R2,R1
                    rom[17] = 16'hD636;  // BCC 0x036
                    rom[18] = 16'hD414;  // BCS 0x014
                    rom[19] = 16'hC036;  // JMP 0x036
                    rom[20] = 16'h4FC8;  // ADD R7,R7,R1
                    rom[21] = 16'h4FC8;  // ADD R7,R7,R1
                    rom[22] = 16'hB050;  // CMP R1,R2
                    rom[23] = 16'hD436;  // BCS 0x036
                    rom[24] = 16'hD61A;  // BCC 0x01A
                    rom[25] = 16'hC036;  // JMP 0x036
                    rom[26] = 16'h4FC8;  // ADD R7,R7,R1
                    rom[27] = 16'h4FC8;  // ADD R7,R7,R1
                    rom[28] = 16'hB050;  // CMP R1,R2
                    rom[29] = 16'hDA36;  // BPL 0x036
                    rom[30] = 16'hD820;  // BMI 0x020
                    rom[31] = 16'hC036;  // JMP 0x036
                    rom[32] = 16'h4FC8;  // ADD R7,R7,R1
                    rom[33] = 16'h4FC8;  // ADD R7,R7,R1
                    rom[34] = 16'hB088;  // CMP R2,R1
                    rom[35] = 16'hD836;  // BMI 0x036
                    rom[36] = 16'hDA26;  // BPL 0x026
                    rom[37] = 16'hC036;  // JMP 0x036
                    rom[38] = 16'h4FC8;  // ADD R7,R7,R1
                    rom[39] = 16'h4FC8;  // ADD R7,R7,R1
                    rom[40] = 16'hB0C8;  // CMP R3,R1
                    rom[41] = 16'hDE36;  // BVC 0x036
                    rom[42] = 16'hDC2C;  // BVS 0x02C
                    rom[43] = 16'hC036;  // JMP 0x036
                    rom[44] = 16'h4FC8;  // ADD R7,R7,R1
                    rom[45] = 16'h4FC8;  // ADD R7,R7,R1
                    rom[46] = 16'hB088;  // CMP R2,R1
                    rom[47] = 16'hDC36;  // BVS 0x036
                    rom[48] = 16'hDE32;  // BVC 0x032
                    rom[49] = 16'hC036;  // JMP 0x036
                    rom[50] = 16'h4FC8;  // ADD R7,R7,R1
                    rom[51] = 16'h4FC8;  // ADD R7,R7,R1
                    rom[52] = 16'hEF02;  // OUT 0x02,R7
                    rom[53] = 16'hF000;  // HLT
                    rom[54] = 16'h1CEE;  // LDI R6,238
                    rom[55] = 16'hED02;  // OUT 0x02,R6
                    rom[56] = 16'hF000;  // HLT
                end
                1: begin // t18_slow_echo.asm (25 words)
                    rom[0] = 16'h125A;  // LDI R1,90
                    rom[1] = 16'hE340;  // OUT 0x40,R1
                    rom[2] = 16'hE440;  // IN R2,0x40
                    rom[3] = 16'hB088;  // CMP R2,R1
                    rom[4] = 16'hD216;  // BNE 0x016
                    rom[5] = 16'h12A5;  // LDI R1,165
                    rom[6] = 16'hE340;  // OUT 0x40,R1
                    rom[7] = 16'hE640;  // IN R3,0x40
                    rom[8] = 16'hE840;  // IN R4,0x40
                    rom[9] = 16'h1A01;  // LDI R5,1
                    rom[10] = 16'h1C00;  // LDI R6,0
                    rom[11] = 16'hED40;  // OUT 0x40,R6
                    rom[12] = 16'hEE40;  // IN R7,0x40
                    rom[13] = 16'hB1F0;  // CMP R7,R6
                    rom[14] = 16'hD216;  // BNE 0x016
                    rom[15] = 16'h4DA8;  // ADD R6,R6,R5
                    rom[16] = 16'h1E08;  // LDI R7,8
                    rom[17] = 16'hB1B8;  // CMP R6,R7
                    rom[18] = 16'hD20B;  // BNE 0x00B
                    rom[19] = 16'h1E01;  // LDI R7,1
                    rom[20] = 16'hEF02;  // OUT 0x02,R7
                    rom[21] = 16'hF000;  // HLT
                    rom[22] = 16'h1EEE;  // LDI R7,238
                    rom[23] = 16'hEF02;  // OUT 0x02,R7
                    rom[24] = 16'hF000;  // HLT
                end
                2: begin // t21_bubble_sort.asm (47 words)
                    rom[0] = 16'h1240;  // LDI R1,64
                    rom[1] = 16'h1401;  // LDI R2,1
                    rom[2] = 16'h165A;  // LDI R3,90
                    rom[3] = 16'h3640;  // ST [R1],R3
                    rom[4] = 16'h4250;  // ADD R1,R1,R2
                    rom[5] = 16'h1603;  // LDI R3,3
                    rom[6] = 16'h3640;  // ST [R1],R3
                    rom[7] = 16'h4250;  // ADD R1,R1,R2
                    rom[8] = 16'h16FF;  // LDI R3,255
                    rom[9] = 16'h3640;  // ST [R1],R3
                    rom[10] = 16'h4250;  // ADD R1,R1,R2
                    rom[11] = 16'h1680;  // LDI R3,128
                    rom[12] = 16'h3640;  // ST [R1],R3
                    rom[13] = 16'h4250;  // ADD R1,R1,R2
                    rom[14] = 16'h1600;  // LDI R3,0
                    rom[15] = 16'h3640;  // ST [R1],R3
                    rom[16] = 16'h4250;  // ADD R1,R1,R2
                    rom[17] = 16'h167F;  // LDI R3,127
                    rom[18] = 16'h3640;  // ST [R1],R3
                    rom[19] = 16'h4250;  // ADD R1,R1,R2
                    rom[20] = 16'h163C;  // LDI R3,60
                    rom[21] = 16'h3640;  // ST [R1],R3
                    rom[22] = 16'h4250;  // ADD R1,R1,R2
                    rom[23] = 16'h1681;  // LDI R3,129
                    rom[24] = 16'h3640;  // ST [R1],R3
                    rom[25] = 16'h1E07;  // LDI R7,7
                    rom[26] = 16'h1240;  // LDI R1,64
                    rom[27] = 16'h1C47;  // LDI R6,71
                    rom[28] = 16'h2640;  // LD R3,[R1]
                    rom[29] = 16'h4A50;  // ADD R5,R1,R2
                    rom[30] = 16'h2940;  // LD R4,[R5]
                    rom[31] = 16'hB118;  // CMP R4,R3
                    rom[32] = 16'hD423;  // BCS 0x023
                    rom[33] = 16'h3840;  // ST [R1],R4
                    rom[34] = 16'h3740;  // ST [R5],R3
                    rom[35] = 16'h4250;  // ADD R1,R1,R2
                    rom[36] = 16'hB070;  // CMP R1,R6
                    rom[37] = 16'hD21C;  // BNE 0x01C
                    rom[38] = 16'h5FD0;  // SUB R7,R7,R2
                    rom[39] = 16'hD21A;  // BNE 0x01A
                    rom[40] = 16'h1240;  // LDI R1,64
                    rom[41] = 16'h2640;  // LD R3,[R1]
                    rom[42] = 16'hE702;  // OUT 0x02,R3
                    rom[43] = 16'h1247;  // LDI R1,71
                    rom[44] = 16'h2840;  // LD R4,[R1]
                    rom[45] = 16'hE910;  // OUT 0x10,R4
                    rom[46] = 16'hF000;  // HLT
                end
                3: begin // t19_raw_dependences.asm (27 words)
                    rom[0] = 16'h1211;  // LDI R1,17
                    rom[1] = 16'h4448;  // ADD R2,R1,R1
                    rom[2] = 16'h4688;  // ADD R3,R2,R1
                    rom[3] = 16'h56D0;  // SUB R3,R3,R2
                    rom[4] = 16'h1820;  // LDI R4,32
                    rom[5] = 16'h3700;  // ST [R4],R3
                    rom[6] = 16'h2B00;  // LD R5,[R4]
                    rom[7] = 16'h4D68;  // ADD R6,R5,R5
                    rom[8] = 16'h3D80;  // ST [R6],R6
                    rom[9] = 16'h2F80;  // LD R7,[R6]
                    rom[10] = 16'hB1F0;  // CMP R7,R6
                    rom[11] = 16'hD00D;  // BEQ 0x00D
                    rom[12] = 16'h10EE;  // LDI R0,238
                    rom[13] = 16'h41C8;  // ADD R0,R7,R1
                    rom[14] = 16'h9000;  // SHL R0,R0
                    rom[15] = 16'hA000;  // SHR R0,R0
                    rom[16] = 16'h9000;  // SHL R0,R0
                    rom[17] = 16'hE200;  // IN R1,0x00
                    rom[18] = 16'h4240;  // ADD R1,R1,R0
                    rom[19] = 16'hE340;  // OUT 0x40,R1
                    rom[20] = 16'hE440;  // IN R2,0x40
                    rom[21] = 16'hB088;  // CMP R2,R1
                    rom[22] = 16'hD219;  // BNE 0x019
                    rom[23] = 16'h5688;  // SUB R3,R2,R1
                    rom[24] = 16'hD01A;  // BEQ 0x01A
                    rom[25] = 16'h10EE;  // LDI R0,238
                    rom[26] = 16'hF000;  // HLT
                end
                4: begin // t17_io_ports.asm (22 words)
                    rom[0] = 16'h1280;  // LDI R1,128
                    rom[1] = 16'h4248;  // ADD R1,R1,R1
                    rom[2] = 16'hE400;  // IN R2,0x00
                    rom[3] = 16'hE601;  // IN R3,0x01
                    rom[4] = 16'h185B;  // LDI R4,91
                    rom[5] = 16'hE902;  // OUT 0x02,R4
                    rom[6] = 16'hEA02;  // IN R5,0x02
                    rom[7] = 16'hE910;  // OUT 0x10,R4
                    rom[8] = 16'h1803;  // LDI R4,3
                    rom[9] = 16'hE911;  // OUT 0x11,R4
                    rom[10] = 16'hEA10;  // IN R5,0x10
                    rom[11] = 16'hE920;  // OUT 0x20,R4
                    rom[12] = 16'hEC21;  // IN R6,0x21
                    rom[13] = 16'hEC22;  // IN R6,0x22
                    rom[14] = 16'h1802;  // LDI R4,2
                    rom[15] = 16'hE931;  // OUT 0x31,R4
                    rom[16] = 16'hEC30;  // IN R6,0x30
                    rom[17] = 16'hEE41;  // IN R7,0x41
                    rom[18] = 16'hEEFF;  // IN R7,0xFF
                    rom[19] = 16'hE9FF;  // OUT 0xFF,R4
                    rom[20] = 16'hE903;  // OUT 0x03,R4
                    rom[21] = 16'hF000;  // HLT
                end
                default: ;
            endcase
        end
    endtask
    localparam N_DIRECTED = 5;
    // @@DIRECTED_END@@

    initial begin
        errors = 0; seed = 32'h5EED_D5D8;
        total_cycles = 0; total_stalls = 0; total_retired = 0;
        rst_n = 1'b0; switches = 8'h3C; buttons = 5'b10101;
        for (k = 0; k < 256; k = k + 1) begin m_mem[k] = 8'h00; m_echo[k] = 8'h00; echo[k] = 8'h00; end
        model_reset;

        for (p = 0; p < N_DIRECTED; p = p + 1) begin
            load_directed(p);
            run_program("directed");
        end
        $display("directed programs: %0d, errors so far %0d", N_DIRECTED, errors);

        for (p = 0; p < 40; p = p + 1) begin
            switches = $random(seed); buttons = $random(seed);
            gen_random(150 + ({$random(seed)} % 300));
            run_program("random");
        end
        $display("random programs: 40, total instructions retired %0d, cycles %0d, I/O stall cycles %0d",
                 total_retired, total_cycles, total_stalls);

        if (errors == 0) $display("TESTBENCH: PASS");
        else             $display("TESTBENCH: FAIL (%0d errors)", errors);
        $finish;
    end

endmodule
