# DSD-8: Non-Pipelined Baseline vs. 3-Stage Pipeline (Measured Comparison)

*Team: DSD8-Debuggers · Baseline design: [`baseline_report.md`](baseline_report.md) · Pipeline design: [`pipeline_design_report.md`](pipeline_design_report.md)*

All numbers below are **measured** on the two RTL implementations in this repository: `rtl_baseline/` (multi-cycle) and `rtl/` (pipeline). They use the same benchmarks, the same harness, the same synthesis flow and the same correctness check. Every number can be regenerated with one command: `python scripts/compare_cores.py`.

---

## 1. Executive summary

| | Baseline (multi-cycle, non-pipelined) | 3-stage pipeline | Change |
|---|---:|---:|---:|
| Instructions in flight | 1 | up to 3 | |
| CPI, 13 benchmarks | 3.168 | **1.340** | **2.36× fewer cycles** |
| CPI without I/O waits | 3.000 | 1.175 | 2.55× |
| Total cycles (3,084 instructions) | 9,769 | **4,132** | −57.7% |
| Fmax (ECP5-25F, median of 5 seeds) | 90.3 MHz | 85.0 MHz | −5.9% |
| Execution time, all benchmarks | 108.15 µs | **48.59 µs** | **2.23× faster** |
| LUT4 / flip-flops | 647 / 81 | 803 / 166 | +24% / +105% |
| Conformance (golden-trace diff) | 34 / 34 | 34 / 34 | identical behaviour |
| Mutation testing | 17 / 17 detected | 24 / 24 detected | |
| Predicted cycles before the pipeline was built | – | 4,138 | measured 4,132 (−0.15%) |

**Bottom line:** the pipeline executes the same programs, with bit-identical traces, in **2.23× less time** for **24% more logic** and a 6% slower clock. All of its remaining overhead is fill, taken-branch flushes and peripheral waits, and it is accounted for to the cycle.

![same program, same clock](img/cmp_multiply.svg)

---

## 2. Methodology

| Aspect | How it was kept fair |
|---|---|
| Functionality | identical ISA, frozen ports and retire trace. Both cores pass the same 34 conformance programs and the same system testbench (`tb_dsd8_system.v` with `PIPELINE = 0/1`). |
| Programs | 13 benchmarks, 3,084 dynamic instructions: spec samples (multiply, popcount), memory fill/sum, bubble sort, Fibonacci, nested loops, signed compare, RAW chain, SLOW_ECHO I/O, four constrained-random programs |
| Cycle counting | `sim/perf_harness.v` uses **only the frozen `dsd8_cpu` ports** (`retire`, `halted`, `io_*`), counting from reset release to the HLT retire, identically for both cores. A run counts only if its trace matches the golden model. |
| Peripherals | same `sim/peripherals.v`. SLOW_ECHO's 0–7-cycle delay depends on *when* a request starts, so stall counts differ slightly between cores (517 vs 509). That is real behaviour, not noise. |
| Implementation | Yosys `synth_ecp5` + nextpnr-ecp5, LFE5U-25F CABGA381, 100 MHz target, **5 placement seeds**, median reported. Only the `dsd8_cpu` core is synthesised (IMEM and I/O bus are outside it in both designs). |

---

## 3. The two microarchitectures side by side

| | Baseline | Pipeline |
|---|---|---|
| Organisation | 3-state FSM: FETCH → EXECUTE → WRITEBACK, one instruction at a time | 3 stages IF \| EX \| WB, overlapped |
| Pipeline registers | none (PC held; `imem_data` acts as the IR) | IF/EX (25 bits), EX/WB (57 bits) |
| Commit point | end of WRITEBACK | stores: end of EX; registers/flags: end of WB |
| Data hazards | impossible (sequential) | WB→EX register bypass, 0 cycles |
| Flag hazards | impossible | WB→EX flag bypass, 0 cycles |
| Taken JMP/Bcc | 3 cycles like any instruction | 1 + 1 flush bubble |
| I/O wait | WRITEBACK repeats | IF + EX frozen, WB drains |
| HLT | FSM → HALTED | jump-to-self + stop fetch |
| `control_unit` | Moore/Mealy FSM, 2 state bits | pipeline controller, 7 state bits (valid bits) |
| Retire | combinational in the commit cycle | from the EX/WB register |

Reset release and the first straight-line instructions on each core (RTL waveforms):

| Baseline: every instruction takes 3 cycles | Pipeline: after a 2-cycle fill, one retires every cycle |
|---|---|
| ![baseline](img/td_reset_alu.svg) | ![pipeline](img/tdp_fill_stream.svg) |

---

## 4. Performance per benchmark (measured)

| Benchmark | Instr | Baseline cycles | Baseline CPI | Pipeline cycles | Pipeline CPI | Speed-up (cycles) | Speed-up (time) |
|---|---:|---:|---:|---:|---:|---:|---:|
| `sample01_multiply` | 51 | 153 | 3.000 | 61 | 1.196 | 2.51× | 2.36× |
| `sample02_popcount` | 44 | 132 | 3.000 | 55 | 1.250 | 2.40× | 2.26× |
| `t07_mem_fill` | 328 | 984 | 3.000 | 392 | 1.195 | 2.51× | 2.36× |
| `t21_bubble_sort` | 479 | 1,437 | 3.000 | 565 | 1.180 | 2.54× | 2.39× |
| `t22_fibonacci` | 95 | 285 | 3.000 | 110 | 1.158 | 2.59× | 2.44× |
| `t23_nested_loops` | 821 | 2,463 | 3.000 | 1,078 | 1.313 | 2.28× | 2.15× |
| `t15_signed_compare` | 46 | 138 | 3.000 | 63 | 1.370 | 2.19× | 2.06× |
| `t19_raw_dependences` | 25 | 81 | 3.240 | 37 | 1.480 | 2.19× | 2.06× |
| `t18_slow_echo` | 78 | 317 | 4.064 | 164 | 2.103 | 1.93× | 1.82× |
| `rand_s001` | 263 | 835 | 3.175 | 339 | 1.289 | 2.46× | 2.32× |
| `rand_s002` | 283 | 980 | 3.463 | 435 | 1.537 | 2.25× | 2.12× |
| `rand_s003` | 296 | 1,019 | 3.443 | 442 | 1.493 | 2.31× | 2.17× |
| `rand_s004` | 275 | 945 | 3.436 | 391 | 1.422 | 2.42× | 2.28× |
| **total** | **3,084** | **9,769** | **3.168** | **4,132** | **1.340** | **2.36×** | **2.23×** |

Time speed-up = cycle speed-up × (85.0 / 90.3). Every run of both cores matched the golden trace.

**Patterns:**
* **Straight-line, memory-heavy code** (mem_fill, bubble sort, Fibonacci) gains most: 2.5–2.6×. Its many RAW and load-use dependences cost **nothing** because of the bypass.
* **Tight loops** (nested_loops: a 3-instruction inner loop, 1 taken branch per 3 instructions) gain least among the compute benchmarks, 2.28×, because every iteration pays a flush bubble.
* **I/O-bound code** (slow_echo) gains least overall, 1.93×. The peripheral's wait cycles are the same on both cores, so only the non-waiting part speeds up (Amdahl's law).

---

## 5. Where the cycles go

| Component | Baseline | Pipeline |
|---|---:|---:|
| Useful work (3,084 instructions) | 9,252 (3 per instruction) | 3,084 (1 per instruction) |
| Pipeline fill (2 cycles × 13 programs) | – | 26 |
| Taken-branch flush bubbles | – | 513 |
| Data/flag hazard stalls | – | **0** (448 RAW + 545 flag dependences, all bypassed) |
| I/O wait cycles | 517 | 509 |
| **Total** | **9,769** | **4,132** |

![occupancy, multiply loop](img/occ_multiply.svg)

The occupancy chart shows the whole story of the pipeline: the staircase is one instruction per cycle, `EX«` marks a bypassed operand or flag, and the single ✗ per loop iteration is the flush after `JMP 004`.

---

## 6. Prediction vs. measurement

Before the pipeline existed, its cycle count was predicted from the golden traces with the model *cycles = instructions + 2 + taken branches + I/O waits* (partition IF | EX | WB, full forwarding).

| Benchmark | Predicted (with the pipeline's own I/O waits) | Measured | Δ |
|---|---:|---:|---:|
| 9 non-random benchmarks | 2,525 total | 2,525 total | **0** |
| `rand_s001` / `s004` | 339 / 391 | 339 / 391 | 0 |
| `rand_s002` / `s003` | 434 / 441 | 435 / 442 | +1 / +1 |

The two +1s are both a **taken branch to the very next address**, which a trace-based profile sees as "not taken" (the next PC is PC + 1 either way) while the hardware still flushes. So the pipeline's timing behaviour is understood completely, and that is strong evidence its hazard logic does exactly what was designed and nothing else. (`tb_dsd8_system.v` enforces the same model cycle by cycle on 10,304 instructions.)

Against the original prediction (which used the baseline's I/O-wait counts): 4,138 predicted vs 4,132 measured, **−0.15%**.

---

## 7. Implementation cost

| Metric (ECP5 LFE5U-25F) | Baseline | Pipeline | Change |
|---|---:|---:|---:|
| LUT4 | 647 | 803 | +24% |
| Flip-flops | 81 | 166 | +105% (+85 bits: IF/EX 25 + EX/WB 57 + valid bits) |
| Distributed RAM (DMEM 256×8) | 32 | 32 | 0 |
| PFUMX / L6MUX21 | 216 / 104 | 290 / 154 | wider muxes (bypass) |
| Logic levels (yosys `ltp`) | 31 | 34 | +3 (bypass compare + mux) |
| **Fmax median** (min–max, 5 seeds) | **90.3 MHz** (88.4–92.9) | **85.0 MHz** (81.5–87.6) | **−5.9%** |
| Critical path | RF → DMEM addr → DMEM read → WB mux → RF | EX/WB → bypass compare/mux → DMEM addr → DMEM read → WB mux → EX/WB | |

**Why pipelining did not raise the clock here.** The baseline's frozen ports give its FSM no operand or IR latches, so its "3 states" never shortened the clock path: the whole read → compute → write path was always one cycle long. The pipeline keeps that same EX path, which is dominated by the 256-byte DMEM read, and adds the bypass mux in front of it. Pipelining here buys **CPI**, not clock. Pre-computing the bypass selects one stage early was tried and gave no measurable gain (85.3 MHz, +53 LUTs), so it was rejected (pipeline report §9).

**Performance per area:** (time speed-up) / (LUT ratio) = 2.23 / 1.24 ≈ **1.8× more work per LUT per second**.

---

## 8. Behaviour side by side (RTL waveforms)

| Scenario | Baseline | Pipeline |
|---|---|---|
| Branch | ![b](img/td_branch.svg) | ![p](img/tdp_branch.svg) |
| I/O wait (SLOW_ECHO) | ![b](img/td_io_stall.svg) | ![p](img/tdp_io_stall.svg) |
| Halt | ![b](img/td_halt.svg) | ![p](img/tdp_halt.svg) |

* **Branch:** the baseline spends 3 cycles on a branch whether it is taken or not. The pipeline spends 1 cycle when not taken and 2 when taken (the flush). It also needs a *flag bypass* that the baseline never had to think about.
* **I/O wait:** both cores wait the same peripheral cycles. The pipeline, however, still completes the older instruction during the first wait cycle.
* **Halt:** the baseline simply moves to HALTED. The pipeline must stop fetching and squash an already-fetched instruction (the `LDI R7,0xEE` in the diagram never executes).

---

## 9. Verification effort and risk

| | Baseline | Pipeline |
|---|---|---|
| Unit testbenches changed | – | 1 rewritten (`tb_control_unit`), 1 extended (`tb_dsd8_system`: exact timing model); 8 reused unchanged |
| Mutants needed | 17 | 24 (+10 pipeline-specific hazard bugs) |
| Bugs invisible to conformance | 2 / 17 | **5 / 24** (post-HLT fetch, PC park, wrong-path I/O, R14 write-through, LED read-back) |
| Kinds of hazard to verify | none | RAW, load-use, flags, control, I/O freeze, HLT drain, reset fill |
| Debug view | FSM state | per-stage occupancy (GUI chart + `occ_*.svg`) |

The pipeline is **harder to verify**. More of its possible bugs hide from the trace (wrong-path and post-HLT effects), which made the system-level bench with an exact timing model and the controller bench essential, not optional. Both cores pass everything.

---

## 10. Conclusions

1. **The 3-stage pipeline is the better design for this ISA:** 2.23× faster for 24% more LUTs, with identical architectural behaviour.
2. **Full forwarding was essential.** 993 of the 3,084 instructions (32%) had a distance-1 register or flag dependence. Without bypassing, each would have stalled for one cycle.
3. **Branches are the remaining bottleneck:** 513 of the 4,132 cycles (12.4%) are flush bubbles. A static *backward-taken* predictor with early target decode would remove most of them. If all were removed the speed-up would reach 2.70× in cycles.
4. **The clock did not improve**, because EX still holds the RF-read → DMEM → WB-mux path. Splitting EX (4 stages) would raise Fmax but bring back load-use stalls. That trade-off should be evaluated with the same scripts.
5. **The method worked:** the hazard profile predicted the pipeline to within 0.15% before any RTL was written, and the measured result explains every cycle.

---

## 11. Reproduce

```text
python scripts/compare_cores.py              # perf + synth for both cores -> build/compare/summary.md
python scripts/compare_cores.py --no-synth   # perf only (fast)
python scripts/make_timing_diagrams.py       # every diagram in doc/img/
python tools/gui/server.py                   # http://127.0.0.1:8080 (pipeline, shows the speed-up live)
                                             # http://127.0.0.1:8080/baseline (multi-cycle)
```
