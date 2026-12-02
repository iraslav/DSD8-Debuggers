# DSD-8 3-Stage Pipeline: How We Implemented It

*Team: DSD8-Debuggers · Add-on to the baseline multi-cycle core ([`baseline_report.md`](baseline_report.md)) · Comparison: [`baseline_vs_pipeline.md`](baseline_vs_pipeline.md)*

---

## 0. Results at a glance

| Check | Result |
|---|---|
| Microarchitecture | 3-stage **IF \| EX \| WB** pipeline with **full forwarding** (WB→EX register bypass + flag bypass) |
| Frozen interfaces | **unchanged**: all 11 module names and port lists identical to the baseline; `tb/tb_dsd8.v` unmodified |
| Lint (`verilator -Wall`) | **clean** |
| Unit + system testbenches | **10 / 10 PASS**, including a rewritten pipeline-controller bench (directed properties + 200,000 random cycles) and the system bench with an **exact cycle-timing model** |
| Conformance (golden-trace diff) | **34 / 34 PASS**, first time the RTL was run |
| Mutation testing (24 injected hazard and datapath bugs) | **24 / 24 detected** |
| Measured CPI (13 benchmarks) | **1.340** (baseline: 3.168), so **2.36× fewer cycles** |
| Cycle count vs. analytical model | **exact** on 11/13 benchmarks; the other two are off by 1 cycle each, fully explained (§8.4) |
| Fmax (ECP5-25F, median of 5 seeds) | **85.0 MHz** (baseline 90.3), so **2.23× faster in wall-clock time** |
| Area | 803 LUT4 (+24%), 166 FF (+85 flip-flops, almost all pipeline registers) |
| Interactive GUI | `python tools/gui/server.py` → pipeline view at `/`, baseline view at `/baseline` |

---

## 1. Goal and constraints

Goal: overlap instruction execution to approach CPI 1 while still producing **exactly the same retire trace** as the golden model. The rules that constrained the design:

| Constraint (spec) | Consequence for the pipeline |
|---|---|
| Frozen module names and port lists (§5) | `control_unit` keeps its 16 ports, so it cannot be told whether an instruction is "valid". It therefore owns the pipeline valid bits internally (§3). |
| One retire per instruction, in program order, all `retire_*` describing the same instruction (R22) | `retire_*` come from the **last** pipeline register (EX/WB). Bubbles never retire. |
| Register file returns the OLD value on a same-cycle read (R14) | No write-through allowed, so forwarding must be an explicit **bypass** in front of the register-file read ports |
| I/O handshake: request, port and data stable until `io_ready`; no state change while waiting (R19–R21) | the I/O stage **freezes** the stages before it and inserts bubbles after it |
| LD, LDI, IN never touch the flags; only 8 ops write them | the flag bypass and the `flags_we` pipeline bit follow exactly the baseline rule |
| HLT: retire once, then `halted`, PC held on the HLT | HLT must stop fetching and squash the instruction behind it |

### 1.1 Why IF | EX | WB with full forwarding

Before writing any RTL we profiled the 13 benchmark programs from their golden traces ([`baseline_vs_pipeline.md`](baseline_vs_pipeline.md) §4). That profile was the basis for choosing the partition:

* 16.6% of all instructions are **taken branches**, so the stage that resolves branches must be as early as possible. A 3-stage design that resolves in stage 2 pays **1** bubble per taken branch; one that resolves in stage 3 pays **2**.
* 92.5% of conditional branches **directly follow their flag-setting instruction**, so the flags must be bypassed or nearly every branch stalls.
* 14.5% of instructions have a **distance-1 register dependence**, so register bypassing is needed too.

Predicted cycles for the four candidate designs: IF|EX|WB with forwarding 4,138; IF|EX|WB without forwarding 5,131; IF|ID|EX with forwarding 4,649; IF|ID|EX without 5,097. **IF | EX | WB with full forwarding** was chosen. The built design then measured **4,132**.

---

## 2. Architecture

```mermaid
flowchart LR
    subgraph IF["IF: fetch"]
        PC["prog_counter"] -->|imem_addr| IMEM["instr_memory<br/>(outside core)"]
    end
    IMEM -->|imem_data| IFEX[["IF/EX register<br/>pc_x, ir_x"]]
    subgraph EX["EX: execute"]
        DEC["instr_decoder"] --> RF1["register_file<br/>read ports"]
        RF1 --> MA{{"bypass A"}}
        RF1 --> MB{{"bypass B"}}
        MA -->|op_a| ALU["alu"]
        MB -->|op_b| ALU
        MA -->|address| DMEM["data_memory<br/>(store commits here)"]
        MB -->|data| DMEM
        ALU --> WBM{{"WB mux"}}
        DMEM --> WBM
        DEC -->|imm8| WBM
        IO["io_bus<br/>(outside core)"] -->|io_rdata| WBM
        MB -->|io_wdata| IO
        BR["branch test<br/>(control_unit)"]
    end
    IFEX --> DEC
    WBM -->|wd_x| EXWB[["EX/WB register<br/>pc_w ir_w rd_w wd_w flags_w mem_*"]]
    ALU -->|ZNCV| EXWB
    subgraph WB["WB: write back + retire"]
        RF2["register_file<br/>write port"]
        FL["flags_reg"]
        RET["retire_*"]
    end
    EXWB --> RF2
    EXWB --> FL
    EXWB --> RET
    EXWB -. "wd_w (bypass)" .-> MA
    EXWB -. "wd_w (bypass)" .-> MB
    EXWB -. "flags_w (flag bypass)" .-> BR
    BR -. "redirect (taken JMP/Bcc, HLT)" .-> PC
```

| Stage | Work done | Modules involved |
|---|---|---|
| **IF** | PC → IMEM; at the edge, `{pc, imem_data}` enter IF/EX; PC ← PC+1 or redirect | `prog_counter`, `instr_memory` |
| **EX** | decode, register read, **WB→EX bypass**, ALU, data-memory read (and store write at the end of the cycle), write-back value selection, branch test with **flag bypass**, I/O handshake | `instr_decoder`, `register_file` (read), `alu`, `data_memory`, `io_bus`, `control_unit` |
| **WB** | register-file write, flags write, **retire** | `register_file` (write), `flags_reg` |

### 2.1 Pipeline registers

| Register | Fields | Bits | Loaded when |
|---|---|---:|---|
| IF/EX | `pc_x` (9), `ir_x` (16) | 25 | `pc_en` (so it holds during an I/O stall) |
| EX/WB | `pc_w` (9), `ir_w` (16), `rd_w` (3), `wd_w` (8), `flags_w` (4), `mem_we_w` (1), `mem_addr_w` (8), `mem_data_w` (8) | 57 | every cycle (bubbles are marked invalid by the controller) |
| valid/control (in `control_unit`) | `v_x`, `v_w`, `w_rf`, `w_fl`, `w_hlt`, `stop`, `halted_r` | 7 | every cycle |

The data half and the control half are split on purpose. Data registers live in `dsd8_cpu` next to the datapath, and the valid bits live in the controller that decides squashes and stalls. A bubble is "invalid", never a fake opcode: all 16 opcodes are real instructions, so no encoding could represent a bubble.

---

## 3. The pipeline controller (`rtl/control_unit.v`)

The frozen port list is unchanged, but the module's role changes from an FSM to a **pipeline controller**:

* **Inputs are EX-stage quantities.** `opcode` and `cond` come from the IF/EX instruction register. `flags` is the **forwarded** flag value. `io_ready` comes from the bus.
* **Outputs belong to the stage that uses them**, all qualified with the internal valid bits:

| Output | Stage | Expression |
|---|---|---|
| `pc_en` | IF | `!stall && !stop` |
| `pc_load` | IF | `take \|\| ex_hlt` (taken JMP/Bcc, or HLT parking the PC) |
| `mem_we` | EX | `v_x && opcode == ST` |
| `io_rd`, `io_wr` | EX | `v_x && opcode == IN/OUT` (qualified by `io_dir` in `dsd8_cpu`) |
| `wb_sel` | EX | from opcode (LD→1, LDI→2, IN→3, else ALU 0) |
| `rf_we`, `flags_we` | WB | registered `w_rf`, `w_fl` |
| `retire` | WB | registered `v_w` |
| `halted` | – | set the cycle after HLT retires |

with `stall = v_x && opcode == IO && !io_ready`, `take = v_x && (JMP || (Bcc && cond(flags)))`, `ex_hlt = v_x && opcode == HLT`.

**State update at every rising edge:**

```verilog
v_w   <= v_x && !stall;                       // a stall sends a bubble into WB
w_rf  <= v_x && !stall && writes_register(opcode);
w_fl  <= v_x && !stall && is_alu(opcode);     // ADD..CMP only, as in the baseline
w_hlt <= v_x && !stall && opcode == HLT;
if (!stall) v_x <= !(take || ex_hlt || stop); // admit the fetched instruction, or squash it
stop     <= stop || ex_hlt;                   // HLT has passed EX: never fetch again
halted_r <= halted_r || (v_w && w_hlt);       // HLT has retired
```

| Event | IF | EX | WB |
|---|---|---|---|
| normal | fetch PC, PC+1 | execute | commit + retire |
| taken JMP/Bcc in EX | PC ← target; the instruction fetched this cycle is **squashed** (`v_x` ← 0) | branch completes | older instruction retires |
| I/O wait (`io_ready` = 0) | **held** (`pc_en` = 0) | **held**, request stable | older instruction retires in the first stall cycle, then **bubbles** |
| HLT in EX | PC ← HLT's own address, fetched instruction squashed, `stop` set | HLT completes | older instruction retires |
| after HLT | nothing (`pc_en` = 0 forever) | bubble | HLT retires once, then bubbles; `halted` = 1 |
| reset release | first fetch at 0x000 | bubble | bubble (first retire in cycle 3) |

---

## 4. Hazards and how each is handled

### 4.1 Data hazards (RAW) → WB→EX bypass, 0 stall cycles

The register file is written at the **end** of WB, so the instruction in EX reads the *old* value of a register that the instruction in WB is writing (R14 forbids write-through). `dsd8_cpu` adds two bypass multiplexers:

```verilog
wire fwd_a = rf_we && (rd_w == rs1);   wire [7:0] op_a = fwd_a ? wd_w : rd1;   // ALU a, DMEM address
wire fwd_b = rf_we && (rd_w == ra2);   wire [7:0] op_b = fwd_b ? wd_w : rd2;   // ALU b, ST data, OUT data
```

* `rf_we` is the **WB-stage, valid-qualified** write enable (OUT excluded), so a bubble or an OUT can never be forwarded.
* `ra2` already routes the rd field for ST and OUT, so **store data and OUT data are forwarded too**.
* **Distance 2** needs nothing: that register was written at the end of the previous cycle.
* **Load-use** needs nothing: DMEM is read *in EX*, so a load's result is in `wd_w` one cycle later, exactly like an ALU result.

### 4.2 Flag hazard → flag bypass, 0 stall cycles

A Bcc in EX right after a flag-setting instruction in WB would test stale flags, because `flags_reg` updates at the end of WB. The controller's `flags` input is therefore:

```verilog
assign flags_fwd = flags_we ? flags_w : flags_out;   // WB-stage ALU flags if being written, else architectural
```

### 4.3 Control hazard → resolve in EX, squash 1

JMP and Bcc are resolved in EX. When taken, `pc_load` redirects fetch and the one instruction fetched behind the branch is squashed (`v_x` ← 0). Cost: **1 bubble per taken branch**, and nothing when the branch is not taken (predict not-taken).

*Wrong-path safety argument:* the only instruction younger than the one in EX is in IF. A squashed instruction therefore never reaches EX, which is the only stage with side effects: store, I/O request, branch. So a wrong-path ST, OUT or IN can never act. That is also why it is safe for **stores to write data memory at the end of EX**, a cycle before they retire.

### 4.4 I/O stall → freeze IF and EX, drain WB

While an IN/OUT in EX sees `io_ready = 0`:
* `pc_en = 0`: PC and IF/EX hold, so `io_port` (from `ir_x`) and `io_rd`/`io_wr` stay stable.
* `io_wdata = op_b` stays stable as well. In the first stall cycle it may come through the bypass, and afterwards from the register file, which by then holds the same value.
* The **older** instruction in WB still completes in the first stall cycle (that is correct: it is architecturally older). From then on bubbles enter WB, so nothing commits while waiting.
* In the `io_ready = 1` cycle the I/O instruction moves to WB (with `io_rdata` captured in `wd_w` for IN) and fetch resumes.

### 4.5 HLT

In EX, HLT is treated as **"jump to self and stop"**: `pc_load` with `branch_addr = pc_x` (a 1-line mux in `dsd8_cpu`), the instruction behind it squashed, and `stop` set. It then retires from WB exactly once, `halted` rises the next cycle, and `pc_en` stays 0 forever. The PC rests **on the HLT**, as the spec requires (the system testbench checks this for 32 cycles after every program).

### 4.6 Structural hazards

None. Instruction and data memories are separate (Harvard), and the register file's 2 read + 1 write ports exactly cover EX (2 reads) and WB (1 write).

---

## 5. Retire interface in the pipeline

| Output | Source (all from the EX/WB register, i.e. the retiring instruction) |
|---|---|
| `retire` | `v_w` |
| `retire_pc`, `retire_ir` | `pc_w`, `ir_w` |
| `retire_rf_we/addr/data` | `rf_we`, `rf_we ? rd_w : 0`, `rf_we ? wd_w : 0` |
| `retire_mem_we/addr/data` | `mem_we_w`, `mem_we_w ? mem_addr_w : 0`, `mem_we_w ? mem_data_w : 0` |
| `retire_flags` | `flags_we ? flags_w : flags_out`, the flags *after* the instruction |

---

## 6. Timing diagrams (generated from the RTL)

All diagrams come from `python scripts/make_timing_diagrams.py`. They are simulations of `rtl/`, not drawings.

**6.1 Fill and steady state.** Reset releases. IF, then EX, then WB, and from the third cycle on **one instruction retires every cycle**.

![fill and stream](img/tdp_fill_stream.svg)

**6.2 Forwarding.** `ADD R2,R1,R1` uses R1 written by the LDI right before it (`fwd_a` and `fwd_b`: the register file still shows 00, the operands show 11). `ST [R4],R3` gets its data bypassed. `ADD R6,R5,R5` uses the value just **loaded** by LD: load-use with no stall.

![forwarding](img/tdp_forwarding.svg)

**6.3 Branches.** At cycle 7 BEQ is in EX while CMP is in WB. `flags_fwd = 1010` although `flags_out` is still `0000`: that is the **flag bypass**. The branch is taken, so the NOP fetched behind it becomes a bubble (cycle 8). BNE is not taken, so there is no bubble. At cycle 11 `pc_load` rises again: HLT parking the PC.

![branches](img/tdp_branch.svg)

**6.4 I/O stall.** OUT 0x40 waits in EX (red columns) with `io_wr` and the port held. The LDI ahead of it retires in the first stall cycle, then bubbles. IN 0x40 repeats the pattern, and `ADD R3,R2,R2` then uses the IN result through the bypass.

![I/O stall](img/tdp_io_stall.svg)

**6.5 Halt.** HLT in EX: `pc_load` parks the PC, `stop` rises, the `LDI R7,0xEE` behind it is squashed and **never executes**. HLT retires once, then `halted` rises.

![halt](img/tdp_halt.svg)

### 6.6 Pipeline occupancy charts

One row per *dynamic* instruction and one column per clock cycle. Crossed-out rows were fetched on the wrong path and flushed.

![occupancy multiply](img/occ_multiply.svg)

![occupancy raw](img/occ_raw.svg)

![occupancy slow echo](img/occ_slow_echo.svg)

---

## 7. What changed relative to the baseline

| File | Change |
|---|---|
| `rtl/control_unit.v` | **rewritten**: FSM → pipeline controller (valid bits, squash, stall, HLT stop) |
| `rtl/dsd8_cpu.v` | **rewritten**: IF/EX and EX/WB registers, bypass muxes, flag bypass, HLT park mux, retire from WB |
| `alu.v`, `register_file.v`, `prog_counter.v`, `instr_decoder.v`, `instr_memory.v`, `flags_reg.v`, `data_memory.v`, `io_bus.v`, `dsd8_top.v` | **unchanged** (same files as the baseline) |
| `rtl_baseline/` | copy of the baseline RTL, kept for side-by-side measurement |
| `tb/tb_control_unit.v` | **rewritten** for the pipeline controller |
| `tb/tb_dsd8_system.v` | new `PIPELINE` timing model (exact cycle check); works for both cores |
| `sim/gui_harness.v` | pipeline probes (every stage, valid bits, stall/flush/bypass); the baseline harness moved to `sim/gui_harness_baseline.v` |
| `tools/gui/` | `pipeline.html` (new view), `baseline.html` (old view), server serves both cores |
| `scripts/` | `compare_cores.py` (new), `perf_report.py --rtl`, `run_wave.py --core`, pipeline mutants, pipeline diagrams |

Because every other module is untouched, all their unit testbenches carried over without modification. That is a direct benefit of the frozen-interface discipline.

---

## 8. Verification

### 8.1 Testbenches

| Testbench | What it proves for the pipeline |
|---|---|
| `tb_control_unit.v` (rewritten) | **Directed properties**: first retire in cycle 3 after reset and then one retire per cycle; every opcode's EX side effects and WB commit one cycle later, CMP writing no register; all 8 conditions × 16 flag patterns give `pc_load` exactly when taken and **exactly one bubble** per taken branch; I/O stalls of 0–7 and 200 cycles freeze `pc_en`, hold the request, and let only the older instruction retire; after HLT exactly one retire, then `halted`, `pc_en = 0` forever. **Random**: 200,000 cycles of random opcodes, conditions, flags, `io_ready` and resets against a cycle-level reference model. |
| `tb_dsd8_system.v` (`PIPELINE = 1`) | full core vs. an independent Verilog ISA model on 45 programs (5 directed + 40 of fully random 16-bit words): all ten retire fields, protocol, I/O request stability, PC parked on HLT, final registers and memory, **and the exact retire timing**: gap = 1, +1 after a taken branch, 3 after reset, + stall cycles. **10,304 instructions in 13,860 cycles** (the same programs take 33,378 on the baseline). |
| 8 module benches (ALU exhaustive + random, decoder exhaustive, register file, PC, flags, DMEM, I/O bus) | unchanged modules, unchanged benches, all pass |
| Conformance, `tb_dsd8.v` + golden model | **34 / 34**, including `t19_raw_dependences` (every hazard type back-to-back) and `t14_branches` (8 conditions × taken/not-taken) |

### 8.2 Bugs during implementation

The pipelined RTL passed conformance and the system bench on its first simulation. The problems found during this phase were all in the **testbench** and were fixed there:

| # | Symptom | Found by | Root cause |
|---|---|---|---|
| 1 | `tb_control_unit` reported "first retire not in cycle 3" and a wrong retire count | first run of the new bench | the bench released reset at a falling edge, so its first sample was already pipeline cycle 2. The expectation was wrong, not the RTL. |
| 2 | random-phase mismatches in `tb_control_unit` | same | the bench's reset and restart code let a clock edge pass without stepping its reference model |
| 3 | stall cycles attributed to the wrong instruction | design review of `tb_dsd8_system` | in a pipeline an older instruction may retire *during* a younger one's first stall cycle. The bench now credits that stall to the next retire. |

### 8.3 Mutation testing (`python scripts/mutation_check.py`)

24 bugs were injected, one per copy of the repository. The first 10 are pipeline-specific.

| Mutation | Injected bug | Unit/system | Conformance |
|---|---|:---:|:---:|
| `no_bypass_a` | no WB→EX bypass on operand A | ✔ | ✔ |
| `no_bypass_b` | no bypass on operand B / store data / OUT data | ✔ | ✔ |
| `no_flag_bypass` | Bcc after a flag-setter tests the old flags | ✔ | ✔ |
| `no_branch_squash` | wrong-path instruction not squashed | ✔ | ✔ |
| `stall_no_freeze` | I/O stall does not freeze fetch | ✔ | ✔ |
| `stall_no_bubble` | stalled instruction retires every stall cycle | ✔ | ✔ |
| `hlt_no_stop` | fetch continues after HLT | ✔ | **✘** |
| `hlt_no_park` | PC not parked on the HLT | ✔ | **✘** |
| `store_on_bubble` | a squashed ST still writes memory | ✔ | ✔ |
| `io_on_bubble` | a squashed IN/OUT still drives the bus | ✔ | **✘** |
| `ignore_io_ready` | handshake ignored | ✔ | ✔ |
| `flags_lag` | `retire_flags` shows the old flags | ✔ | ✔ |
| `stale_rf_fields` | `retire_rf_addr` not zeroed | ✔ | ✔ |
| `out_writes_register` | OUT writes R[rs] | ✔ | ✔ |
| `st_data_from_rs2` | ST data from the wrong field | ✔ | ✔ |
| `cmp_writes_register` | CMP writes a register | ✔ | ✔ |
| `ld_sets_flags` | LD writes the flags | ✔ | ✔ |
| `branch_cond_swapped` | BCS tests C = 0 | ✔ | ✔ |
| `shr_arithmetic` | SHR shifts in the sign | ✔ | ✔ |
| `sub_carry_inverted` | SUB carry = borrow | ✔ | ✔ |
| `rf_write_through` | register file forwards internally (violates R14) | ✔ | **✘** |
| `pc_no_wrap` | PC saturates at 0x1FF | ✔ | ✔ |
| `dmem_not_cleared` | DMEM starts as X | ✔ | ✔ |
| `io_leds_on_read` | IN from 0x02 overwrites the LEDs | ✔ | **✘** |

**24 / 24 detected; conformance alone catches 19 / 24.** The five it misses are worth understanding:
* `hlt_no_stop`, `hlt_no_park`, `io_on_bubble`: effects **after HLT or on the wrong path** never appear in the retire trace. Only the system bench's PC-park check and the I/O-stub side-effect checks see them.
* `rf_write_through` is **functionally invisible** in this pipeline, because the bypass already delivers the same value. Only the R14 register-file unit test can enforce the spec here.
* `io_leds_on_read` has no trace field.

### 8.4 Cycle-exact agreement with the analytical model

The comparison report predicted `cycles = instructions + 2 + taken branches + I/O stall cycles` for this design. Measured against the pipeline's own stall counts, that formula is **exact for 11 of 13 benchmarks**. The two random programs (`rand_s002`, `rand_s003`) take 1 extra cycle each. Each contains one **taken branch whose target is the next address**. The trace-based profile cannot tell that apart from "not taken" (the next PC is PC+1 either way), but the hardware does flush it. So every cycle of the pipeline is accounted for.

---

## 9. Implementation results and timing

| Metric | Baseline | Pipeline |
|---|---:|---:|
| ECP5 LUT4 | 647 | 803 (+24%) |
| ECP5 flip-flops | 81 | 166 (+85: the IF/EX and EX/WB registers plus valid bits) |
| Distributed RAM (DMEM) | 32 | 32 |
| Logic levels (yosys `ltp`) | 31 | 34 |
| Fmax median, 5 seeds (min–max) | 90.3 MHz (88.4–92.9) | **85.0 MHz** (81.5–87.6) |
| Critical path | RF → DMEM address → DMEM read → WB mux → RF | **EX/WB `ir_w`/`rd_w` → bypass compare → bypass mux → DMEM address → DMEM read → WB mux → EX/WB** |

**Why the clock got slightly slower, not faster.** The pipeline removes the register-file *write* from the critical path, but it adds the bypass comparator and multiplexer in front of the operands. The rest of the EX path (256-byte DMEM read + WB mux) is the same length as before. Net: −6% Fmax, which is far smaller than the 2.36× CPI gain.

**An optimization we tried and rejected.** We pre-computed the bypass selects one cycle early: compare the register numbers while the next instruction is still in IF, register the result, and leave only a flop-driven mux select in EX. Result: 85.3 MHz median (within placement noise of 85.0) at the cost of 53 extra LUTs. The critical path simply moved to the unavoidable IR → register read → DMEM read → WB mux path. We kept the simpler design; the experiment is recorded here so nobody repeats it.

---

## 10. Design-decision record

| # | Decision | Alternatives | Why |
|---|---|---|---|
| P1 | IF \| EX \| WB partition | IF \| ID \| EX; 2-stage | Branches resolve in stage 2 (1 bubble instead of 2). Predicted 4,138 vs 4,649 cycles; measured 4,132. |
| P2 | Full forwarding (register + flags) | stall on every dependence | Without it: predicted 5,131 cycles instead of 4,138 (24% more cycles). The cost is two 8-bit bypass muxes, a 4-bit flag mux and two 3-bit comparators. |
| P3 | Valid bits inside `control_unit` | add a `valid` port; encode bubbles as NOP | Ports are frozen, and a NOP *is* a real instruction that retires, so a bubble can't be one |
| P4 | Stores commit at the end of EX | commit in WB | No store-to-load forwarding path needed (LD in EX the next cycle reads the new value). Safe because nothing in EX is ever squashed (§4.3). |
| P5 | I/O performed in EX with a full freeze | perform I/O in WB | Keeps one side-effect stage, and wrong-path I/O is impossible by construction. The older instruction in WB still drains. |
| P6 | HLT as "jump to self + stop" | freeze PC on HLT's successor | Meets "PC holds HLT's address" with a single 9-bit mux, and reuses the redirect path |
| P7 | Predict not-taken, no branch predictor | static backward-taken | Simplest correct design first. Prediction is quantified as future work in the comparison report. |
| P8 | Rejected: pre-computed bypass selects | (see §9) | No measurable Fmax gain, +53 LUTs |

---

## 11. Limitations and future work

* **Taken branches** now cost most of the remaining cycles (≈ 513 of 4,132). A static *backward-taken* predictor with early target decode in IF would remove most loop-closing bubbles. Upper bound if every taken-branch bubble disappeared: 3,619 cycles (2.70× vs. baseline).
* **I/O stalls** are a property of the peripherals and can't be pipelined away with a blocking handshake.
* **Fmax:** the EX stage still contains RF read + bypass + 256-byte DMEM read. A 4-stage design (splitting DMEM access from the ALU) would raise the clock but bring back load-use stalls.
* As in the baseline, data memory is cleared at power-up only, and the design has not been run on a board.
