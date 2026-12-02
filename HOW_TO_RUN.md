# How to Run: DSD-8 3-Stage Pipeline (+ Baseline for Comparison)

This project contains **two processors**:

| Folder | Core | Description |
|---|---|---|
| `rtl/` | **3-stage pipeline** (IF \| EX \| WB, full forwarding) | the main design: tests, conformance and synthesis run on this |
| `rtl_baseline/` | multi-cycle baseline (non-pipelined, CPI 3) | kept for side-by-side comparison |

---

## 1. Prerequisites

| Tool | Used for | Check |
|---|---|---|
| Python 3 | all scripts | `python --version` |
| Icarus Verilog (`iverilog`, `vvp`) | simulation | `iverilog -V` |
| GTKWave | waveforms | `gtkwave --version` |
| Yosys | synthesis | `yosys -V` |
| nextpnr-ecp5 *(for Fmax)* | place and route | `nextpnr-ecp5 --version` |
| Verilator *(for lint)* | lint | `verilator_bin --version` |

All of these come in the **OSS CAD Suite**, whose `bin` folder must be on `PATH`. No Python packages are needed.

Open **PowerShell** (or Git Bash) in the project folder:

```powershell
cd "C:\Users\Engr. Ali\Desktop\DSD8-Debuggers-pipeline"
```

> No `make` on Windows: use the `python ...` commands. On Linux, the `make` targets in the Makefile do the same.

---

## 2. Run every check on the pipeline (do this first)

```powershell
python scripts/run_all.py
```

Expected ending:

```
10 / 10 passed          <- unit + system testbenches
34 / 34 passed          <- conformance vs golden model
lint: clean (verilator --lint-only -Wall)
ALL CHECKS PASSED
```

---

## 3. Interactive GUI (live pipeline simulation in the browser)

```powershell
python tools/gui/server.py
```

| Address | View |
|---|---|
| **http://127.0.0.1:8080/** | **3-stage pipeline** |
| http://127.0.0.1:8080/baseline | multi-cycle baseline (same programs, for comparison) |

Stop the server with **Ctrl + C**. Use `--port 9000` if 8080 is busy.

### Using the pipeline view

1. Pick a program from the dropdown, or type your own in the editor (Source tab).
2. Click **Assemble & Simulate** (`Ctrl + Enter`). The server simulates the real `rtl/` with Icarus Verilog, and also runs the **baseline** on the same program.
3. Play it back:

| Control | Key | Action |
|---|---|---|
| ▶ Run / ⏸ Pause | `Space` | animate at the speed slider rate |
| ▶ cycle | `→` | one clock cycle |
| ⏭ retire | `Shift + →` | jump to the next instruction retire |
| ◀ | `←` | one cycle back |
| ⏮ / ⏭⏭ | | start / end |
| click a listing row | | breakpoint (stops when that instruction enters EX) |
| click an occupancy column or the waveform | | jump to that cycle |
| + / − | | zoom the occupancy chart or the waveform |

### What you see

| Panel | Shows |
|---|---|
| **Header** | golden-model check (✓ MATCHES), **speed-up vs baseline** (e.g. *baseline 153 cyc → pipeline 61 cyc = 2.51× fewer cycles*), CPI, flushes, stall cycles, bypass count |
| **Program listing** | `IF` / `EX` / `WB` tags on the three instructions currently in the pipeline |
| **Datapath, 3 stages** | the three stage bands with the instruction in each, pipeline registers (red = frozen by an I/O stall, dashed = flush), **purple bypass paths** when forwarding happens, an **orange redirect path** on taken branches, amber commits in WB |
| **Pipeline stages** | each stage's instruction and status (bubble, held, waiting for io_ready, taken, bypass A/B, flag bypass, retire) plus hazard badges |
| **Pipeline occupancy chart** | instruction × cycle table: `IF` `EX` `WB` cells, `EX«` = operand/flags bypassed, `stall` / `hold` = I/O wait, `✗` = flushed wrong-path instruction (crossed out) |
| **Registers / flags / board** | R0–R7 (amber = being written in WB, purple = being bypassed), ZNCV, LEDs, 7-segment |
| **Waveform** | IF pc, EX instruction (or bubble), WB pc, pc_en, pc_load, stall, fwd_a, fwd_b, enables, I/O handshake, retire |
| **Data memory** | 256 bytes (orange = store in this cycle) |
| **Retire trace** | every retired instruction with ✓/✗ against the golden model |

Good programs to try: `sample01_multiply` (loop, flushes), `t19_raw_dependences` (every hazard, bypassing), `t18_slow_echo` (I/O stalls), `t21_bubble_sort` (long run).

Direct link for demos: `http://127.0.0.1:8080/?program=t18_slow_echo&cycle=10`

---

## 4. Waveforms in GTKWave

```powershell
python scripts/run_wave.py tests/conformance/t19_raw_dependences.asm                    # pipeline
python scripts/run_wave.py tests/conformance/t19_raw_dependences.asm --core baseline    # baseline
```

GTKWave opens with the signals already arranged:
- **Pipeline:** IF pc/instr, EX valid/pc/instr, WB valid/pc/instr, pc_en, pc_load, stall, take, fwd_a, fwd_b, operands, wd, flags, I/O, retire.
- **Baseline:** FSM state, PC, IR, enables, datapath, I/O, retire.

Options: `--switches 0x3C`, `--buttons 0x1F`, `--no-open` (only write `build/wave/*.vcd` + `.gtkw`).

The **GTKWave** button in the GUI opens the run you are looking at.

---

## 5. Compare baseline vs pipeline

```powershell
python scripts/compare_cores.py              # cycles + area + Fmax for both cores (synthesis: a few minutes)
python scripts/compare_cores.py --no-synth   # cycles only (about a minute)
```

Output: a side-by-side table per benchmark (cycles, speed-up in cycles and in time, prediction) plus an area/Fmax table, saved to `build/compare/summary.md`.

The individual steps, if you need them:

```powershell
python scripts/perf_report.py --label baseline --rtl rtl_baseline
python scripts/perf_report.py --label pipeline3
python scripts/synth_report.py --label baseline --rtl rtl_baseline --seeds 5
python scripts/synth_report.py --label pipeline3 --seeds 5
python scripts/perf_report.py --compare build/perf/baseline.json build/perf/pipeline3.json
```

---

## 6. Timing diagrams

```powershell
python scripts/make_timing_diagrams.py
```

All of these are regenerated from RTL simulation into `doc/img/`:

| Files | Content |
|---|---|
| `tdp_*.svg` | pipeline: fill/steady state, forwarding, branch flush, I/O stall, HLT |
| `occ_*.svg` | pipeline occupancy charts (multiply loop, RAW chain, SLOW_ECHO) |
| `td_*.svg` | baseline: reset/ALU, load/store, branch, I/O stall, HLT |
| `cmp_multiply.svg` | retire rate of both cores on the same program |

---

## 7. Individual tests

```powershell
python scripts/run_unit_tests.py                 # 10 testbenches
python scripts/run_conformance.py                # 34 programs vs the golden model
python scripts/run_conformance.py t14_branches   # one program
python scripts/mutation_check.py                 # 24 injected bugs (pipeline hazards + datapath), ~30 min
```

Run the system testbench on the **baseline** core (it has a timing model for both):

```powershell
iverilog -g2005 -s tb_dsd8_system '-Ptb_dsd8_system.PIPELINE=0' -o build/sysb.vvp rtl_baseline/dsd8_cpu.v rtl_baseline/prog_counter.v rtl_baseline/instr_decoder.v rtl_baseline/register_file.v rtl_baseline/alu.v rtl_baseline/flags_reg.v rtl_baseline/data_memory.v rtl_baseline/control_unit.v rtl_baseline/io_bus.v tb/tb_dsd8_system.v
vvp -n build/sysb.vvp
```

---

## 8. Write your own program

```asm
; myprog.asm
        LDI R1, 5
        LDI R2, 3
        ADD R3, R1, R2     ; uses R1/R2 just written -> bypassed in the pipeline
        CMP R3, R1
        BNE SKIP           ; flags bypassed; taken -> 1 flush bubble
        LDI R7, 0xEE
SKIP:   OUT 0x02, R3
        HLT
```

Paste it into the GUI editor, or run `python scripts/run_wave.py myprog.asm`. Copy it into `tests/conformance/` to make it a permanent test (it runs on the pipeline with `run_conformance.py`).

Instruction set: `LDI rd,imm` · `LD rd,[rs]` · `ST [rs],rd` · `ADD/SUB/AND/OR/XOR rd,rs1,rs2` · `SHL/SHR rd,rs` · `CMP rs1,rs2` · `JMP label` · `BEQ/BNE/BCS/BCC/BMI/BPL/BVS/BVC label` · `IN rd,port` · `OUT port,rs` · `NOP` · `HLT` · `MOV rd,rs`. End every program with `HLT`.

---

## 9. Reports

| File | Contents |
|---|---|
| `doc/pipeline_design_report.md` | **how the 3-stage pipeline was implemented**: stages, pipeline registers, controller, hazards, timing diagrams, verification, synthesis |
| `doc/baseline_vs_pipeline.md` | **measured comparison** with the non-pipelined baseline |
| `doc/baseline_report.md` | the baseline design (its RTL is in `rtl_baseline/`) |

Preview in VS Code with **Ctrl + Shift + V**. The Mermaid diagrams render on GitHub, or in VS Code with a Mermaid extension.

---

## 10. Troubleshooting

| Problem | Fix |
|---|---|
| `iverilog` / `vvp` not found | add the OSS CAD Suite `bin` folder to `PATH`, reopen the terminal |
| `vvp` segfaults when run by hand in Git Bash | use PowerShell. The Python scripts already work around it. |
| `verilator` "Can't exec C:/Users/Engr." | use `python scripts/run_all.py` (it calls `verilator_bin` directly) |
| GUI page doesn't open | browse to http://127.0.0.1:8080 yourself, and keep the server terminal open |
| port in use | `python tools/gui/server.py --port 9000` |
| `-P...` argument error in PowerShell | put the argument in single quotes: `'-Ptb_dsd8_system.PIPELINE=0'` |
| program never halts | end it with `HLT`, and make sure loops terminate (max-cycles limit) |
| clean start | delete the `build` folder |
