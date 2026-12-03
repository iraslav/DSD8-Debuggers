// gui_harness_baseline.v -- (BASELINE multi-cycle core, compiled from rtl_baseline/) cycle-by-cycle probe harness for the interactive
// simulator (tools/gui/server.py) and for GTKWave timing diagrams.
//
// Same wiring as tb/tb_dsd8.v (dsd8_cpu + instr_memory + io_bus +
// sim/peripherals.v), plus:
//   - LOG_FILE : one text line per clock cycle, sampled at the FALLING
//                edge (mid-cycle, when every combinational value of that
//                cycle has settled). Fields are documented in
//                tools/gui/server.py (CYCLE_FIELDS).
//   - TRACE_FILE: the same 10-field retire trace as tb_dsd8.v
//   - VCD_FILE : full waveform dump for GTKWave
//   - SWITCHES / BUTTONS : board inputs, so IN 0x00/0x01 can be driven
//
// NOTE: the probes reach into the baseline's internals
// (uut.u_cu.state, uut.u_rf.regs[...]). A pipelined core keeps the
// same frozen ports but different internals -- give it its own probe
// list (see doc/baseline_vs_pipeline.md, "Re-using the tooling").
//
// Not a tb_*.v file on purpose: run_unit_tests.py must not pick it up.

`timescale 1ns/1ps

module gui_harness_baseline;

    parameter IMAGE      = "program.hex";
    parameter LOG_FILE   = "gui_cycles.log";
    parameter TRACE_FILE = "gui_dut.trace";
    parameter VCD_FILE   = "gui_wave.vcd";
    parameter SWITCHES   = 8'h00;
    parameter BUTTONS    = 5'h00;
    parameter MAX_CYCLES = 20000;
    parameter DUMP_VCD   = 1;

    reg clk, rst_n;
    wire [8:0]  imem_addr;
    wire [15:0] imem_data;
    wire [7:0]  io_port, io_wdata, io_rdata;
    wire        io_rd, io_wr, io_ready;
    reg  [7:0]  switches;
    reg  [4:0]  buttons;
    wire [7:0]  leds, seg_value, seg_enable;
    wire [7:0]  periph_port, periph_wdata, periph_rdata;
    wire        periph_rd, periph_wr, periph_ready;
    wire        halted, retire;
    wire [8:0]  retire_pc;
    wire [15:0] retire_ir;
    wire        retire_rf_we, retire_mem_we;
    wire [2:0]  retire_rf_addr;
    wire [7:0]  retire_rf_data, retire_mem_addr, retire_mem_data;
    wire [3:0]  retire_flags;

    initial clk = 1'b0;
    always #5 clk = ~clk;

    dsd8_cpu uut (
        .clk(clk), .rst_n(rst_n), .imem_addr(imem_addr), .imem_data(imem_data),
        .io_port(io_port), .io_wdata(io_wdata), .io_rdata(io_rdata),
        .io_rd(io_rd), .io_wr(io_wr), .io_ready(io_ready),
        .halted(halted), .retire(retire), .retire_pc(retire_pc), .retire_ir(retire_ir),
        .retire_rf_we(retire_rf_we), .retire_rf_addr(retire_rf_addr), .retire_rf_data(retire_rf_data),
        .retire_mem_we(retire_mem_we), .retire_mem_addr(retire_mem_addr),
        .retire_mem_data(retire_mem_data), .retire_flags(retire_flags)
    );

    instr_memory #(.IMAGE(IMAGE)) imem (.clk(clk), .addr(imem_addr), .data(imem_data));

    io_bus io_bus_inst (
        .clk(clk), .rst_n(rst_n), .io_port(io_port), .io_wdata(io_wdata), .io_rdata(io_rdata),
        .io_rd(io_rd), .io_wr(io_wr), .io_ready(io_ready), .switches(switches), .buttons(buttons),
        .leds(leds), .seg_value(seg_value), .seg_enable(seg_enable),
        .periph_port(periph_port), .periph_wdata(periph_wdata), .periph_rdata(periph_rdata),
        .periph_rd(periph_rd), .periph_wr(periph_wr), .periph_ready(periph_ready)
    );

    dsd8_ref_peripherals peripherals (
        .clk(clk), .rst_n(rst_n), .periph_port(periph_port), .periph_wdata(periph_wdata),
        .periph_rdata(periph_rdata), .periph_rd(periph_rd), .periph_wr(periph_wr),
        .periph_ready(periph_ready)
    );

    integer flog, ftr, seq, cycle;

    initial begin
        rst_n = 1'b0;
        switches = SWITCHES;
        buttons  = BUTTONS;
        flog = $fopen(LOG_FILE, "w");
        ftr  = $fopen(TRACE_FILE, "w");
        seq = 1;
        cycle = 0;
        if (DUMP_VCD) begin
            $dumpfile(VCD_FILE);
            $dumpvars(0, gui_harness_baseline);
        end
        repeat (4) @(posedge clk);
        @(negedge clk);          // release away from the rising edge: no race
        rst_n = 1'b1;
    end

    // ---- per-cycle probe line, sampled mid-cycle ----
    always @(negedge clk) begin
        $fdisplay(flog,
            "C %0d %0d %0d %03x %04x %0d%0d%0d%0d%0d%0d%0d%0d%0d%0d%0d %0d %02x %02x %02x %02x %02x %02x %02x %02x %02x %02x %02x %02x %02x %02x %02x %02x %02x %02x %02x %x %x %x %0d %0d %0d %02x %0d %02x %02x",
            cycle, rst_n, uut.u_cu.state, uut.pc, imem_data,
            uut.pc_en, uut.pc_load, uut.rf_we, uut.mem_we, uut.flags_we,
            io_rd, io_wr, io_ready, halted, retire, uut.cu_io_rd,
            uut.wb_sel,
            uut.rd1, uut.rd2, uut.alu_result, uut.wd, uut.dmem_rdata,
            io_port, io_wdata, io_rdata,
            uut.u_rf.regs[0], uut.u_rf.regs[1], uut.u_rf.regs[2], uut.u_rf.regs[3],
            uut.u_rf.regs[4], uut.u_rf.regs[5], uut.u_rf.regs[6], uut.u_rf.regs[7],
            leds, seg_value, seg_enable,
            uut.flags_out, uut.alu_flags, retire_flags, uut.ra2,
            retire_rf_we, retire_rf_addr, retire_rf_data,
            retire_mem_we, retire_mem_addr, retire_mem_data);
    end

    // ---- retire trace (identical format to tb_dsd8.v) ----
    always @(posedge clk) begin
        if (rst_n && retire) begin
            $fdisplay(ftr, "%04d %03x %04x %01d %01d %02x %01d %02x %02x %01d%01d%01d%01d",
                      seq, retire_pc, retire_ir,
                      retire_rf_we, retire_rf_addr, retire_rf_data,
                      retire_mem_we, retire_mem_addr, retire_mem_data,
                      retire_flags[3], retire_flags[2], retire_flags[1], retire_flags[0]);
            seq <= seq + 1;
        end
        cycle <= cycle + 1;
    end

    // ---- stop: two cycles after halted (so the HALTED state is visible) ----
    initial begin
        @(posedge rst_n);
        while (!halted && cycle < MAX_CYCLES) @(posedge clk);
        repeat (2) @(posedge clk);
        @(negedge clk);
        #1;
        $fdisplay(flog, "END %0d %0d", cycle, halted);
        $fclose(flog);
        $fclose(ftr);
        $finish;
    end

endmodule
