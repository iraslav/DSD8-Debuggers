// perf_harness.v -- microarchitecture-independent cycle counter.
//
// Uses ONLY dsd8_cpu's frozen ports (retire, halted, io_*), never any
// internal signal, so the same harness measures the baseline multi-cycle
// core and any pipelined replacement identically (scripts/perf_report.py).
//
// Counts, from the first cycle after reset is released:
//   cycles   up to and including the cycle in which HLT retires
//   retired  retire pulses (= instructions, HLT included)
//   stalls   cycles with an I/O request outstanding and io_ready = 0
// and writes the standard retire trace so the run can be checked against
// the golden model (a fast core that computes the wrong thing is not fast).

`timescale 1ns/1ps

module perf_harness;

    parameter IMAGE      = "program.hex";
    parameter TRACE_FILE = "perf.trace";
    parameter MAX_CYCLES = 500000;

    reg clk, rst_n;
    wire [8:0]  imem_addr;
    wire [15:0] imem_data;
    wire [7:0]  io_port, io_wdata, io_rdata;
    wire        io_rd, io_wr, io_ready;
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
        .io_rd(io_rd), .io_wr(io_wr), .io_ready(io_ready), .switches(8'h00), .buttons(5'h00),
        .leds(leds), .seg_value(seg_value), .seg_enable(seg_enable),
        .periph_port(periph_port), .periph_wdata(periph_wdata), .periph_rdata(periph_rdata),
        .periph_rd(periph_rd), .periph_wr(periph_wr), .periph_ready(periph_ready)
    );
    dsd8_ref_peripherals peripherals (
        .clk(clk), .rst_n(rst_n), .periph_port(periph_port), .periph_wdata(periph_wdata),
        .periph_rdata(periph_rdata), .periph_rd(periph_rd), .periph_wr(periph_wr),
        .periph_ready(periph_ready)
    );

    integer f, seq, cycles, retired, stalls;
    reg     done;

    initial begin
        f = $fopen(TRACE_FILE, "w");
        seq = 1; cycles = 0; retired = 0; stalls = 0; done = 0;
        rst_n = 1'b0;
        repeat (4) @(posedge clk);
        @(negedge clk);          // release away from the rising edge: no race
        rst_n = 1'b1;
    end

    always @(posedge clk) begin
        if (rst_n && !done) begin
            cycles = cycles + 1;
            if ((io_rd || io_wr) && !io_ready) stalls = stalls + 1;
            if (retire) begin
                retired = retired + 1;
                $fdisplay(f, "%04d %03x %04x %01d %01d %02x %01d %02x %02x %01d%01d%01d%01d",
                          seq, retire_pc, retire_ir,
                          retire_rf_we, retire_rf_addr, retire_rf_data,
                          retire_mem_we, retire_mem_addr, retire_mem_data,
                          retire_flags[3], retire_flags[2], retire_flags[1], retire_flags[0]);
                seq = seq + 1;
                if (retire_ir[15:12] == 4'hF) done = 1;
            end
        end
    end

    initial begin
        @(posedge rst_n);
        while (!done && cycles < MAX_CYCLES) @(posedge clk);
        #1;
        $display("PERF cycles=%0d retired=%0d stalls=%0d halted=%0d", cycles, retired, stalls, done);
        $fclose(f);
        $finish;
    end

endmodule
