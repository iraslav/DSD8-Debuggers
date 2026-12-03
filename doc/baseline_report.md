# DSD-8 Baseline Processor: Design and Verification Report

> **In this (pipeline) project the baseline RTL lives in `rtl_baseline/`**, and `rtl/` holds the 3-stage pipeline. Commands below that mention `rtl/` refer to the original baseline project. To exercise the baseline here, use `--rtl rtl_baseline` / `--core baseline` or the `/baseline` GUI view. See [`baseline_vs_pipeline.md`](baseline_vs_pipeline.md) for the measured comparison.

*Team: DSD8-Debuggers · Microarchitecture: 3-state multi-cycle FSM (baseline for the planned 3-stage pipeline) · Toolchain: Icarus Verilog 14 (devel), Yosys 0.71, Verilator 5.055, nextpnr-ecp5, GTKWave*

---

## 0. Results at a glance

| Check | Result | Evidence |
|---|---|---|
| Lint (`verilator --lint-only -Wall`, top `dsd8_top`) | **clean**: no warnings, no inferred latches | `python scripts/run_all.py` |
| Unit testbenches (one per module + system level) | **10 / 10 PASS** | `python scripts/run_unit_tests.py` |
| ALU: exhaustive + constrained-random | **544,488 vectors, 0 mismatches**; every R25 corner value seen ≥ 165 times as *each* operand of *each* op | §8.2 |
| System testbench vs. independent Verilog ISA model | **45 programs, 10,304 instructions, 0 mismatches**, CPI exactly 3 (+ I/O stall cycles) | §8.3 |
| Conformance (golden-trace diff through the supplied `tb_dsd8.v`) | **34 / 34 PASS** (2 spec samples + 24 directed + 8 random) | `python scripts/run_conformance.py` |
| All 16 opcodes + MOV/NOT pseudo-ops, all 8 branch conditions taken **and** not taken | **supported and verified** | §7 |
| Mutation testing (17 classic DSD-8 bugs injected) | **17 / 17 detected** by the unit/system benches (conformance alone: 15 / 17) | §8.6 |
| CPI | **3.000** for every instruction; 3 + *n* for IN/OUT with *n* `io_ready` wait cycles | §10 |
| ECP5-25F post-route Fmax (5 seeds) | **88.4 / 90.3 / 92.9 MHz** (min / median / max) | §9 |
| Area (ECP5) | 647 LUT4 + 81 FF + 32 distributed-RAM cells | §9 |

---

## 1. Microarchitecture

### 1.1 Choice: 3-state multi-cycle FSM

The core is the spec's recommended multi-cycle machine in its minimal form: **FETCH → EXECUTE → WRITEBACK**, plus an absorbing **HALTED** state. Every instruction takes exactly three cycles. IN/OUT stay in WRITEBACK for as many extra cycles as the peripheral holds `io_ready` low.

Why this and not single-cycle or a deeper FSM:

* **Conformance first** (kickoff: "build the plainest machine that works"). All architectural effects of an instruction happen at **one** rising edge, at the end of WRITEBACK. That makes `retire` trivial to get right, and the trace is where marks are won or lost.
* **It is the reference point for the planned 3-stage pipeline.** The three states line up with the stages of a 3-stage pipeline (IF / EX / WB). So the comparison in [`baseline_vs_pipeline.md`](baseline_vs_pipeline.md) isolates what pipelining itself buys: same datapath, same modules, overlapped instead of sequential.
* No DECODE or MEM state is needed. Decoding is pure bit slicing, and both memories read combinationally, so extra states would only add cycles.

### 1.2 Datapath

```mermaid
flowchart LR
    PC["prog_counter<br/>9-bit PC"] -->|imem_addr| IMEM["instr_memory<br/>512x16 ROM<br/>(outside core)"]
    IMEM -->|imem_data = IR| DEC["instr_decoder<br/>pure bit slices"]
    DEC -->|rs1, ra2 = ST/IO ? rd : rs2| RF["register_file<br/>8x8, 2R/1W"]
    RF -->|rd1| ALU["alu"]
    RF -->|rd2| ALU
    ALU -->|ZNCV| FLAGS["flags_reg"]
    RF -->|rd1 = address<br/>rd2 = data| DMEM["data_memory<br/>256x8"]
    DEC -->|imm8| WB{{"WB mux<br/>wb_sel"}}
    ALU -->|result| WB
    DMEM -->|rdata| WB
    IO["io_bus<br/>(outside core)"] -->|io_rdata| WB
    WB -->|wd| RF
    DEC -->|addr9| PC
    RF -->|rd2 = io_wdata| IO
    DEC -->|port| IO
    FLAGS --> CU["control_unit<br/>FSM"]
    DEC -->|opcode, cond| CU
    IO -->|io_ready| CU
```

The PC is **held on the current instruction for all of its cycles** and pulsed once (`pc_en`) in the commit cycle. Because of that, `imem_data` *is* the instruction register (there is no IR-load strobe in the frozen ports), and `pc` *is* `retire_pc`.

### 1.3 Control FSM

```mermaid
stateDiagram-v2
    direction LR
    [*] --> FETCH : rst_n = 0 (synchronous)
    FETCH --> EXECUTE
    EXECUTE --> WRITEBACK
    WRITEBACK --> WRITEBACK : IN/OUT and io_ready = 0 (stall, nothing commits)
    WRITEBACK --> FETCH : commit (any instruction except HLT)
    WRITEBACK --> HALTED : HLT retires
    HALTED --> HALTED
```

| State | What settles / happens | Enables |
|---|---|---|
| FETCH | PC (held) addresses IMEM; `imem_data` settles | none |
| EXECUTE | decoder fields, RF reads, ALU result + flags, DMEM read, branch decision, write-back mux | none |
| WRITEBACK | **commit cycle**: every enable the instruction needs, plus `pc_en` and one `retire` pulse. IN/OUT: `io_rd`/`io_wr` are held here and the commit waits for `io_ready = 1` | per §2 |
| HALTED | `halted = 1`, PC frozen on the HLT, no enable and no retire until reset | none |

The control unit uses the three-process style the guide recommends: a clocked state register, `always @(*)` next-state logic, and `always @(*)` output decode with every output defaulted first, so no latch can be inferred. Outputs are Mealy only where the spec requires it: in WRITEBACK, an I/O instruction's enables depend on `io_ready`.

---

## 2. Control-signal table (as implemented: values in the WRITEBACK/commit cycle)

In FETCH and EXECUTE every enable is 0. `wb_sel` is a pure function of the opcode and is driven in every state.

| Instr | op | `rf_we` | `mem_we` | `flags_we` | `wb_sel` | `pc_en` | `pc_load` | `io_rd` / `io_wr` | `retire` | Notes |
|---|---|---|---|---|---|---|---|---|---|---|
| NOP | 0 | 0 | 0 | 0 | – | 1 | 0 | 0 | 1 | |
| LDI | 1 | 1 | 0 | 0 | 2 (imm8) | 1 | 0 | 0 | 1 | flags untouched |
| LD | 2 | 1 | 0 | 0 | 1 (DMEM) | 1 | 0 | 0 | 1 | address = R[rs1]; **does not set flags** |
| ST | 3 | 0 | 1 | 0 | – | 1 | 0 | 0 | 1 | data = R[bits 11:9] via `ra2` select |
| ADD SUB AND OR XOR | 4–8 | 1 | 0 | 1 | 0 (ALU) | 1 | 0 | 0 | 1 | |
| SHL SHR | 9–A | 1 | 0 | 1 | 0 (ALU) | 1 | 0 | 0 | 1 | rs2 ignored |
| CMP | B | **0** | 0 | 1 | – | 1 | 0 | 0 | 1 | the only flags-without-register row |
| JMP | C | 0 | 0 | 0 | – | 1 | **1** | 0 | 1 | |
| Bcc | D | 0 | 0 | 0 | – | 1 | **taken** | 0 | 1 | taken = f(cond, committed flags) |
| IN | E, dir 0 | 1 when ready | 0 | 0 | 3 (io) | 1 when ready | 0 | `io_rd` held until ready | 1 when ready | |
| OUT | E, dir 1 | 0 | 0 | 0 | – | 1 when ready | 0 | `io_wr` held until ready | 1 when ready | |
| HLT | F | 0 | 0 | 0 | – | **0** | 0 | 0 | 1 | → HALTED |

The control unit cannot see `io_dir` (frozen ports). For opcode E it therefore raises `io_rd`, `io_wr` and `rf_we` together, and `dsd8_cpu` qualifies them (§4).

---

## 3. Module-by-module notes

| Module | Implementation notes |
|---|---|
| `prog_counter` | `if (!rst_n) pc <= 0; else if (pc_en) pc <= pc_load ? branch_addr : pc + 1;` The 9-bit add wraps 0x1FF → 0x000 by construction (tested by `t16_pc_wrap`). |
| `instr_memory` | Array **zero-filled before `$readmemh`**, so words past the program read as NOP (0x0000) instead of X. This matches `dsd8sim.py` exactly. Combinational read. |
| `instr_decoder` | Nine plain bit slices, no `case`, never looks at the opcode. `instr[2:0]` (reserved) is deliberately unused. |
| `register_file` | 8×8, synchronous reset clears all eight registers, write on `we`, two combinational read ports. **No write-through**: a same-cycle read returns the old value (R14), as the reference model does. |
| `alu` | One `case` on the opcode. SUB/CMP computed as `a + ~b + 1` in 9 bits, so bit 8 *is* the DSD-8 "C = no borrow" flag. V uses the sign rule (operand signs agree for ADD / differ for SUB, and the result sign differs from `a`). SHR is **logical** (0 into bit 7). Z and N come from the result for every op. |
| `flags_reg` | 4-bit register `{Z,N,C,V}`, cleared on reset, written only when `flags_we`. |
| `data_memory` | 256×8, synchronous write, combinational read, zero-initialised (decision D1, §11). |
| `control_unit` | §1.3 / §2. |
| `io_bus` | Ports 0x00–0x1F decoded locally and **always ready** (SWITCHES, BUTTONS, LEDS, SEG_VALUE, SEG_ENABLE; the rest of 0x03–0x1F reads 0x00 and discards writes). Every port ≥ 0x20 is forwarded (`periph_rd/wr` are gated so a local access never reaches the peripherals), and `io_ready` follows `periph_ready`. Write registers update only on `io_wr`, which the CPU asserts only in WRITEBACK, so nothing changes while the bus is stalled. Reads of LEDS/SEG return 0x00, as in the golden model. |
| `dsd8_cpu` | Structural plus four pieces of glue (§4). |
| `dsd8_top` | Board top: core + IMEM + `io_bus`, with the peripheral side tied off (`periph_ready = 1`, `periph_rdata = 0`) because `sim/peripherals.v` is simulation-only, plus a 2-digit multiplexed hex seven-segment driver (active-low, ~1.5 kHz digit rate at 100 MHz). |

## 4. Glue logic in `dsd8_cpu`

```verilog
assign ra2 = ((opcode == 4'h3) || (opcode == 4'hE)) ? rd : rs2;   // ST / OUT data register lives in bits 11:9
always @(*) case (wb_sel) 0: wd = alu_result; 1: wd = dmem_rdata; 2: wd = imm8; 3: wd = io_rdata; endcase
wire is_out   = (opcode == 4'hE) && io_dir;
assign rf_we  = cu_rf_we & ~is_out;                                 // OUT never writes a register
assign io_rd  = cu_io_rd & ~io_dir;
assign io_wr  = cu_io_wr &  io_dir;
```

## 5. Retire scheme

This is **scheme A** from guide slide 35: `retire` is high in the commit cycle, and every `retire_*` output is combinational and describes that same instruction.

| Output | Source |
|---|---|
| `retire_pc`, `retire_ir` | `pc`, `imem_data` (held for the whole instruction) |
| `retire_rf_we/addr/data` | `rf_we`, `rf_we ? rd : 0`, `rf_we ? wd : 0` |
| `retire_mem_we/addr/data` | `mem_we`, `mem_we ? rd1 : 0`, `mem_we ? rd2 : 0` |
| `retire_flags` | `flags_we ? {alu Z,N,C,V} : flags_out`: bypasses the ALU flags because `flags_reg` only updates at the end of the commit cycle (avoids the "flags lag one line" bug) |

Unused fields are forced to zero, as required by "stale fields fail".

---

## 6. Timing diagrams

All diagrams below are **generated from RTL simulation** (`python scripts/make_timing_diagrams.py`), not drawn by hand. Values are sampled mid-cycle; amber columns are commit (WRITEBACK) cycles, red columns are I/O stall cycles. For the full waveform of any program, use `python scripts/run_wave.py <prog.asm>` (opens GTKWave with a prepared signal list), or the **VCD / GTKWave** buttons in the GUI.

**6.1 Reset release and the 3-cycle rhythm.** `rst_n` rises; FETCH → EXECUTE → WRITEBACK. `pc_en`, `rf_we` and `retire` pulse **once**, in WRITEBACK. ADD also raises `flags_we`. R3 shows `0x14` from the cycle after the ADD's commit edge.

![reset and ALU timing](img/td_reset_alu.svg)

**6.2 Store then load.** `ST [R1],R3` drives address `rd1 = 10` and data `rd2 = A5` and asserts `mem_we` in its WB cycle. `LD R4,[R1]` reads `dmem_rdata = A5` combinationally, selects it with `wb_sel = 1` and writes R4 at its WB edge.

![load/store timing](img/td_ld_st.svg)

**6.3 Branches.** CMP sets Z=1 at its commit edge (flags `1010`). BEQ, two instructions later, is taken (`pc_load = 1`, PC 002 → 004, skipping the NOP). BNE is not taken (PC 004 → 005).

![branch timing](img/td_branch.svg)

**6.4 The `io_ready` handshake (SLOW_ECHO, port 0x40).** OUT stays in WRITEBACK with `io_wr` and `io_port` held stable and **no enable high** until `io_ready = 1`, then commits and retires once. IN does the same with `io_rd`, and R2 receives 5A only at the end of its ready cycle. The stall never appears in the trace.

![I/O stall timing](img/td_io_stall.svg)

**6.5 Halt.** HLT retires once with `pc_en = 0`. From the next cycle `halted = 1`, the PC stays on the HLT, and nothing ever retires again.

![halt timing](img/td_halt.svg)

---

## 7. Instruction support: verification matrix

Every row is covered by at least one directed conformance program, whose trace is diffed line by line against `dsd8sim.py`. It is also covered by the random conformance programs and by `tb_dsd8_system.v`, which uses fully random 16-bit words, reserved bits included.

| Instruction | Corner cases exercised | Directed tests | Result |
|---|---|---|---|
| NOP | back-to-back; NOP-filled image up to 0x1FF | `t01_nop`, `t16_pc_wrap` | PASS |
| LDI | 0x00/0x01/0x7F/0x80/0xFF; all 8 registers; hex/binary/decimal literals; **LDI 0 must not set Z** | `t02_ldi`, `t03_flags_untouched` | PASS |
| LD | never-written addresses 0x00/0x7F/0x80/0xFF read **0x00, not X**; `LD R1,[R1]` (rd = address register); **LD leaves flags alone**; load-use | `t05`, `t06`, `t07`, `t03`, `t19`, `t21` | PASS |
| ST | addresses 0x00 and 0xFF; `ST [R1],R1`; overwrite; `ST [R0],R0`; 32 consecutive bytes with pointer wrap FF→00; data from bits 11:9 | `t06`, `t07`, `t19`, `t21` | PASS |
| ADD | 7F+01 (N V), FF+01 (Z C), 80+80 (Z C V), 00+00 (Z), FF+FF (N C), 80+FF (C V), 7F+7F (N V), 05+03 (none); `ADD R1,R1,R1` aliasing | `t08_add` | PASS |
| SUB | 01−01 (Z C), 01−FF (borrow, C=0), 80−01 (C V), 00−01 (N), 7F−FF (N V), FF−7F (N C), 7F−80 (N V), 80−7F (C V), 00−00 (Z C); `SUB R6,R6,R6` | `t09_sub` | PASS |
| AND / OR / XOR | results 00 / FF / 01 / 81; **C and V cleared** right after an ADD that set them | `t10_logic` | PASS |
| SHL / SHR | **SHR 0x80 = 0x40 (logical, not 0xC0)**; C = old bit 7 / bit 0; 0x01 >> 1 = 0 (Z C); SHL clears V; rd = rs1 | `t11_shift` | PASS |
| CMP | >, <, = (unsigned and signed), 0 vs 0; **writes no register** (proved by a later ADD) | `t12_cmp` | PASS |
| JMP | forward, backward, to the next address, to 0x1FF, to 0x000 | `t13_jmp`, `t16`, `t24` | PASS |
| Bcc ×8 | **every condition both taken and not taken**; branch to the next address; signed less-than via N ⊕ V | `t14_branches`, `t15_signed_compare`, `t24` | PASS |
| IN | SWITCHES, BUTTONS, LEDS/SEG (read 0x00), UART RX/STATUS, TIMER, unmapped 0x41/0xFF, SLOW_ECHO with 0–7 stall cycles; **IN leaves flags alone** | `t17_io_ports`, `t18_slow_echo`, `t19` | PASS |
| OUT | LEDS, SEG_VALUE, SEG_ENABLE, UART_TX, TIMER_CTRL, unmapped 0xFF and 0x03 (discarded, no stall), SLOW_ECHO (stall), value read back to prove it | `t17`, `t18`, `t19` | PASS |
| HLT | retires once; flags unchanged; PC frozen; no retire afterwards (checked for 32 cycles) | every program, `tb_control_unit`, `tb_dsd8_system` | PASS |
| MOV / NOT (pseudo) | MOV = `OR rd,rs,rs`; NOT = `XOR rd,rs,rmask` with rmask = 0xFF | `t04_mov_not` | PASS |
| PC | wrap 0x1FF → 0x000 | `t16_pc_wrap` | PASS |
| Integration | multiply, popcount, memory fill + sum, bubble sort, Fibonacci, 16×16 nested loops, RAW chains | `sample01/02`, `t07`, `t21`–`t23`, `t19` | PASS |

The pass/fail verdict of each self-checking program was also confirmed from the golden model's final state, so a program that fell into its `FAIL:` path would be caught even though RTL and golden would then agree. For example: `t14` → LEDs = 0x10 (16 checks passed); `t18` → LEDs = 0x01; `t21` → DMEM[40..47] = 00 03 3C 5A 7F 80 81 FF; `t15` → signed minimums 80, FB, FE, 10; `t16` → 8 instructions through 0x1FF.

**Guide coverage checklist (slide 55)**: all 16 opcodes, IN and OUT separately, MOV; 8 conditions × taken/not-taken, forward and backward targets, signed compare via N ⊕ V; Z/N/C/V each set and cleared, carry across 7F/80 and FF/00, LD/LDI/IN leave flags alone; each of R0–R7 as rd, rs1 and rs2 (`t20_all_registers`), aliasing, write-then-read-next; DMEM 0x00 and 0xFF, never-written read = 0, ST-then-LD same and different addresses; PC wrap, every reserved port, unmapped read = 0, SLOW_ECHO stall with OUT then IN. **All covered.**

---

## 8. Verification

### 8.1 Unit testbenches (`tb/`)

Each bench computes its expected values **independently** of the RTL and prints exactly one `TESTBENCH: PASS/FAIL` line.

| Module | Testbench | What it checks | Deliberately not checked |
|---|---|---|---|
| `alu` | `tb_alu.v` | 200 corner×corner vectors, 20,000 constrained-random pairs with coverage bins, then **exhaustive** 8 ops × 256 × 256; non-ALU opcodes produce no X | timing (combinational) |
| `alu` | `tb_alu_example.v` (supplied; fixed a Verilog-2005 syntax error) | one vector per op + R25 corners on ADD/SUB | – |
| `register_file` | `tb_register_file.v` | reset clears all; each register on both ports; `we=0`; **same-cycle read returns OLD value**; 5,000 random ops vs shadow; mid-run reset | – |
| `prog_counter` | `tb_prog_counter.v` | reset beats `pc_en`; hold; increment; **wrap 1FF→000**; load; `pc_load` without `pc_en` holds; 3,000 random cycles | – |
| `instr_decoder` | `tb_instr_decoder.v` | **all 65,536 words**, every field, + the guide's worked encodings | – |
| `flags_reg` | `tb_flags_reg.v` | reset, write only with `flags_we`, all 16 patterns, 2,000 random cycles | – |
| `data_memory` | `tb_data_memory.v` | **all 256 bytes read 0x00 before any write**; write only at the edge and only with `we`; addresses 00/FF; every address; 5,000 random ops | re-clear on a 2nd reset (by design, §12) |
| `control_unit` | `tb_control_unit.v` | full lifecycle of **every opcode** (no enable in FETCH/EXECUTE, exact §2 row in WRITEBACK); **all 8 conds × all 16 flag patterns**; IN/OUT with 0–7 **and 200** stall cycles (request held, nothing commits); HLT → halted forever, then reset; 165 lifecycles | – |
| `io_bus` | `tb_io_bus.v` | local reads/writes, write only with `io_wr`, unmapped 0x03–0x1F, forwarding + `io_ready` passthrough for ports ≥ 0x20, reset | the board-side 7-seg driver (lives in `dsd8_top`) |
| whole core | `tb_dsd8_system.v` | §8.3 | – |

### 8.2 ALU random test and coverage evidence (R24/R25)

20,000 constrained-random pairs (≥ 10,000 required) with fixed seed `0xD5D80001`. Operands are drawn 40% from {00, 01, 7F, 80, FF} and 60% uniformly; the op is uniform over the eight ALU opcodes. **Coverage, as printed by the testbench** (hits of each corner value as operand *a* | operand *b*):

```
  op    00  01  7F  80  FF |  00  01  7F  80  FF
  ADD 187 197 190 213 200 | 192 184 200 207 198
  SUB 204 210 197 209 217 | 213 199 237 230 209
  AND 221 209 191 198 206 | 210 219 185 214 231
  OR  190 202 206 222 181 | 205 194 238 212 200
  XOR 213 231 165 191 196 | 202 184 215 198 220
  SHL 212 231 217 204 207 | 202 191 216 230 189
  SHR 186 200 191 202 203 | 213 198 196 202 214
  CMP 180 207 208 187 200 | 202 190 185 187 200
  minimum hits in any corner bin: 165

  flag observations (clear/set)
  op       Z0    Z1    N0    N1    C0    C1    V0    V1
  ADD   2382    67  1226  1223  1393  1056  1889   560
  SUB   2459    85  1244  1300  1234  1310  1932   612
  AND   1723   805  1962   566  2528     0  2528     0
  OR    2521    11   737  1795  2532     0  2532     0
  XOR   2424    95  1263  1256  2519     0  2519     0
  SHL   2067   416  1405  1078  1385  1098  2483     0
  SHR   2083   386  2469     0  1101  1368  2469     0
  CMP   2405    71  1233  1243  1209  1267  1897   579
```

The bench **fails** if any corner bin is empty, if Z/N are not each seen both ways, if C is not seen both ways for ADD/SUB/SHL/SHR/CMP, or if V is not seen both ways for ADD/SUB/CMP. The zeros in the table are **required** zeros: logic ops never set C or V, shifts never set V, and **SHR can never produce N = 1** (logical shift). The bench asserts that last one explicitly, which catches an arithmetic-shift bug. Signed-overflow coverage: V=1 was observed 560 / 612 / 579 times for ADD / SUB / CMP.

*What this does not prove:* the random phase alone cannot show that every operand **pair** behaves correctly. That is what the exhaustive phase 3 (all 524,288 op/a/b combinations, 0 mismatches) is for.

### 8.3 System-level testbench (`tb/tb_dsd8_system.v`)

The unit benches test modules in isolation, and `tb_dsd8.v` needs the Python golden model to judge its output. This bench closes the gap at unit-test speed. It runs the complete `dsd8_cpu` (+ the real `io_bus`) against an **independent ISA model written in Verilog**, which is a third statement of the spec after `dsd8sim.py` and the RTL. On every retire it compares all ten fields. Every cycle it also checks the retire **protocol**: no X; stale fields zero; PC order (no double or missing retire); no retire during reset, stall or after HLT; **exactly 3 cycles per instruction + stall cycles**; I/O request, port and data stable while `io_ready = 0`; after HLT the PC frozen for 32 cycles. At the end it compares all registers and all 256 DMEM bytes.

Programs: 5 directed (`t14`, `t18`, `t21`, `t19`, `t17`, embedded) plus **40 random programs of fully random 16-bit words**. These have non-zero reserved bits and random ports, and are constrained only so that JMP/Bcc go forward and HLT comes last. A local "slow echo" peripheral on every port ≥ 0x20 inserts 0–7 random wait cycles. **Result: 10,304 instructions, 33,378 cycles, 981 stall cycles, 0 errors.**

### 8.4 Conformance (golden-trace diff)

`scripts/run_conformance.py` assembles each `tests/conformance/*.asm`, runs `dsd8sim.py` for the golden trace, simulates the RTL inside the **unmodified** supplied harness `tb/tb_dsd8.v`, and diffs the traces. **34 / 34 PASS**: the two Appendix B samples, 24 directed programs (§7), and 8 constrained-random programs (`scripts/gen_random_tests.py`, seeds 1–8, 300 body instructions each: every opcode class, forward branches, SLOW_ECHO round trips, LEDs/switches).

### 8.5 Interactive and waveform debugging

See §13: the localhost GUI replays the RTL simulation cycle by cycle and diffs the trace live. GTKWave opens on the same VCD.

### 8.6 Mutation testing: does the suite catch real bugs?

`scripts/mutation_check.py` copies the repository, injects one bug per copy into the RTL (the failure modes listed in the kickoff deck and guide), and runs both the unit testbenches and conformance. The real `rtl/` is never touched.

| Mutation | Injected bug | Unit/system benches | Conformance | Caught by (unit layer) |
|---|---|:---:|:---:|---|
| `shr_arithmetic` | SHR shifts in the sign bit (0x80 >> 1 = 0xC0) | ✔ | ✔ | `tb_alu`, `tb_alu_example`, `tb_dsd8_system` |
| `sub_carry_inverted` | SUB's C means borrow instead of no-borrow | ✔ | ✔ | `tb_alu`, `tb_alu_example`, `tb_dsd8_system` |
| `add_no_overflow` | ADD never sets V | ✔ | ✔ | `tb_alu`, `tb_alu_example`, `tb_dsd8_system` |
| `cmp_writes_register` | `rf_we` asserted for CMP | ✔ | ✔ | `tb_control_unit`, `tb_dsd8_system` |
| `ld_sets_flags` | LD updates the flags | ✔ | ✔ | `tb_control_unit`, `tb_dsd8_system` |
| `branch_cond_swapped` | BCS tests C = 0 | ✔ | ✔ | `tb_control_unit`, `tb_dsd8_system` |
| `ignore_io_ready` | I/O commits before SLOW_ECHO is ready | ✔ | ✔ | `tb_control_unit`, `tb_dsd8_system` |
| `hlt_keeps_pc_en` | HLT advances the PC | ✔ | **✘** | `tb_control_unit`, `tb_dsd8_system` |
| `flags_lag` | `retire_flags` shows the flags *before* the instruction | ✔ | ✔ | `tb_dsd8_system` |
| `stale_rf_fields` | `retire_rf_addr` not zeroed when `rf_we = 0` | ✔ | ✔ | `tb_dsd8_system` |
| `st_data_from_rs2` | ST data taken from bits 5:3 instead of 11:9 | ✔ | ✔ | `tb_dsd8_system` |
| `out_writes_register` | OUT also writes R[rs] | ✔ | ✔ | `tb_dsd8_system` |
| `rf_write_through` | register file forwards a same-cycle write (violates R14) | ✔ | ✔ | `tb_register_file`, `tb_dsd8_system` |
| `pc_no_wrap` | PC saturates at 0x1FF instead of wrapping | ✔ | ✔ | `tb_prog_counter` (conformance: `t16_pc_wrap`) |
| `dmem_not_cleared` | data memory starts as X | ✔ | ✔ | `tb_data_memory`, `tb_dsd8_system` |
| `decoder_rs2_wrong` | rs2 sliced from the wrong bits | ✔ | ✔ | `tb_instr_decoder`, `tb_dsd8_system` |
| `io_leds_on_read` | an IN from port 0x02 overwrites the LEDs | ✔ | **✘** | `tb_io_bus`, `tb_dsd8_system` |

**17 / 17 detected.** Two lessons:

* **Conformance alone missed 2 of 17.** HLT's PC and the LED register have no field in the retire trace: nothing retires after HLT, and OUT is invisible. Those bugs are only caught by the unit and system benches.
* **Before `tb_dsd8_system.v` existed, the unit layer missed 4 of 17** (`flags_lag`, `stale_rf_fields`, `st_data_from_rs2`, `out_writes_register`). All four live in the `dsd8_cpu` glue, which no per-module bench can see. They would only have shown up at integration, which is the most expensive time to find a bug. That finding is why the system bench was written.

### 8.7 Bugs found during this work (bug log)

| # | Where | Symptom | Found by | Root cause / fix |
|---|---|---|---|---|
| 1 | `scripts/run_conformance.py` (supplied) | every DUT trace empty, `$readmemh: Unable to open program.hex` | conformance run | `iverilog -P` only overrides **root** parameters, so `-Ptb_dsd8.imem.IMAGE=…` was silently ignored. Fixed with a generated `defparam` module. |
| 2 | `scripts/run_conformance.py` (supplied) | trace written to a file named `UsersEngr. AliDesktop…` | inspection of build dir | Windows backslashes inside a Verilog string literal are escapes. Paths are now passed with forward slashes. |
| 3 | `tb/tb_alu_example.v` (supplied) | compile error at line 89 | unit test run | bit-select of a function call (`f(...)[7]`) is not legal Verilog-2005; assigned to a temp first |
| 4 | environment | `vvp` segfaults even on `-V` from Git Bash | first simulation | MSYS `ucrt64` DLLs ahead of oss-cad-suite's on PATH. All scripts now put the Icarus `bin` and `lib` first. |
| 5 | `tb/tb_alu.v` (ours) | coverage "hole": SHR N=1 never seen | ALU unit test | the expectation was wrong: logical SHR can never set N. Now asserted to be 0. |
| 6 | `sim/perf_harness.v` (ours) | 154 cycles for 51 instructions (expected 153) | perf report review | reset released in the same timestep as a rising edge (race). Now released on the falling edge. |
| 7 | `scripts/*` (ours) | mutation run hung forever | mutation check | a write-through mutant forms a combinational loop and vvp never advances time. Added simulation timeouts and `--fail-fast`. |
| 8 | `scripts/synth_report.py` (ours) | yosys "fails" intermittently | synthesis | (a) paths with a space are split inside yosys scripts, so yosys now runs with relative paths; (b) ABC temp-file deletion race on Windows, so it retries |

No functional bug was found in the RTL itself after it was first written. Every directed and random program passed on the first run that used the fixed infrastructure. Mutation testing (§8.6) is the evidence that this reflects the RTL being correct, not the tests being weak.

---

## 9. Synthesis results (`python scripts/synth_report.py --seeds 5`)

Only the `dsd8_cpu` core is synthesised. IMEM and `io_bus` are outside it in both the baseline and the pipeline, so the comparison is like-for-like.

| Metric | Value |
|---|---|
| Generic cells (yosys `synth -flatten`) | 6,137 |
| Generic flip-flops | 2,129 (2,048 of them are the 256×8 DMEM, which has no RAM primitive in a generic flow) |
| Longest topological path (yosys `ltp`) | 31 logic levels |
| ECP5 LUT4 | 647 |
| ECP5 TRELLIS_FF | 81 (architecturally 9 PC + 64 register-file + 4 flag bits + the FSM state; the exact count depends on yosys's FSM re-encoding) |
| ECP5 distributed RAM (TRELLIS_DPR16X4) | 32 (= DMEM 256×8) |
| ECP5 CCU2C / PFUMX / L6MUX21 | 15 / 216 / 104 |
| **Post-route Fmax, LFE5U-25F, 5 seeds** | **88.4 / 90.3 / 92.9 MHz** (min / median / max) |
| Critical path | RF register → `rd1` → DMEM address decode → DMEM read → WB mux → RF register: 11.3 ns, of which ~75% is routing |

**Interpretation, which matters for the pipeline comparison:** the frozen `control_unit` ports have no IR-, operand- or ALU-latch strobe. So the baseline's datapath is still **one combinational path per instruction**: the three FSM states lengthen the instruction, not the clock. The critical path is the LD path (register read → memory → write-back). A pipeline that puts a register between "read operands / compute" and "write back" can therefore buy both CPI **and** some clock period.

## 10. Performance (`python scripts/perf_report.py`)

Measured on the RTL with `sim/perf_harness.v`, which uses **only the frozen ports**, so the identical measurement works on the pipeline. Every run's trace also matches the golden model.

| Benchmark | Instr | Cycles | CPI | I/O stall cycles | Time @ 90.3 MHz |
|---|---:|---:|---:|---:|---:|
| `sample01_multiply` | 51 | 153 | 3.000 | 0 | 1.69 µs |
| `sample02_popcount` | 44 | 132 | 3.000 | 0 | 1.46 µs |
| `t07_mem_fill` | 328 | 984 | 3.000 | 0 | 10.89 µs |
| `t21_bubble_sort` | 479 | 1,437 | 3.000 | 0 | 15.91 µs |
| `t22_fibonacci` | 95 | 285 | 3.000 | 0 | 3.16 µs |
| `t23_nested_loops` | 821 | 2,463 | 3.000 | 0 | 27.27 µs |
| `t15_signed_compare` | 46 | 138 | 3.000 | 0 | 1.53 µs |
| `t19_raw_dependences` | 25 | 81 | 3.240 | 6 | 0.90 µs |
| `t18_slow_echo` | 78 | 317 | 4.064 | 83 | 3.51 µs |
| `rand_s001`–`rand_s004` | 1,117 | 3,779 | 3.383 | 428 | 41.85 µs |
| **total** | **3,084** | **9,769** | **3.168** | **517** | **108.15 µs** |

Without I/O the CPI is exactly 3.000. Every cycle above 3 × N is an `io_ready` wait.

---

## 11. Design-decision record

| # | Decision | Alternatives considered | Why this one |
|---|---|---|---|
| D1 | DMEM cleared by an `initial` zero loop | (b) a 256-cycle clearing sequence in `control_unit` | Works in every simulator and on ECP5/Xilinx RAM with init values. (b) costs a state, a mux on addr/wdata and 256 cycles of start-up latency for no gain on either target. Cost: a 2nd reset without reloading does not re-clear DMEM (§12). |
| D2 | 3-state FSM, CPI 3, commit in one cycle | single-cycle; 5-state FETCH/DECODE/EXEC/MEM/WB | Single-cycle has no states to show, and the course recommends multi-cycle. Extra states add CPI without shortening the clock (combinational decode and memories). 3 states line up with the planned 3-stage pipeline. |
| D3 | Retire scheme A (combinational `retire_*` in the commit cycle, ALU-flag bypass) | scheme B (registered copies, retire one cycle later) | No extra registers. Every field describes the instruction committing at that edge by construction, which avoids the "line shifted by one" bug class. |
| D4 | IMEM zero-filled before `$readmemh` | leave the X | Matches `dsd8sim.py` ("unfilled IMEM reads as NOP"). Makes the PC-wrap test possible and turns a runaway PC into NOPs instead of an all-X core. |
| D5 | `io_bus`: local ports always ready, `periph_rd/wr` gated to ports ≥ 0x20 | forward every request | A local access can never start a SLOW_ECHO transaction by accident, and the handshake has one owner per port. |
| D6 | Control unit raises `io_rd`, `io_wr` and `rf_we` for opcode E; `dsd8_cpu` qualifies with `io_dir` | widen the control unit's ports | The ports are frozen. This is the qualification scheme the guide recommends (slide 22). |
| D7 | IN/OUT commit Mealy-style in the `io_ready = 1` cycle | capture `io_rdata` and commit a cycle later | One fewer cycle per I/O and no capture register. The request stays high until the cycle that commits it, as R19/R20 require. |
| D8 | Board top ties the peripheral side off (always ready, reads 0) | include `sim/peripherals.v` | Those models are simulation-only, by the spec's own description. |

## 12. Known limitations and closure argument

* **DMEM is cleared at power-up, not by every reset** (D1). R16 is met for the reset that starts a run, which is how the harness and the board are used. `tb_dsd8_system.v` models and checks this behaviour explicitly. *Accepted* because no supplied test re-asserts reset mid-run, and option (b) remains available if one ever does.
* **Timer and UART receive are not cycle-matched to the golden model.** `dsd8sim.py` never advances `TIMER_COUNT` and never receives UART bytes, while `sim/peripherals.v` counts real cycles. A program that enables the timer and reads it back will differ from the golden trace on any core. That is a property of the supplied models, not of this design. Our tests read the timer only while it is disabled.
* **What conformance cannot see:** OUT has no trace field, and nothing after HLT is visible. These are covered by SLOW_ECHO read-back (`t18`, `t19`), by the LED checks in `tb_dsd8_system.v`, and by the HLT checks in `tb_control_unit.v` and `tb_dsd8_system.v`. Mutation `hlt_keeps_pc_en` (§8.6) is the concrete example of a bug only those unit layers catch.
* **Not verified on hardware.** `dsd8_top` is lint-clean and synthesises, but has not been run on a board, and the seven-segment polarity assumes a Basys-3-style active-low display.

Closure: every opcode, field, flag rule, branch condition, port class and protocol rule is checked by at least two independent layers (unit/system bench + golden-trace diff). The ALU is proved exhaustively. 17 injected classic bugs are each detected. The residual risk is limited to the items listed above, each of which is either a deliberate, documented choice or a property of the supplied reference models.

---

## 13. How to reproduce (Windows PowerShell, Git Bash or Linux)

```text
python scripts/run_all.py                         # lint + 10 unit benches + 34 conformance programs
python scripts/run_unit_tests.py                  # unit benches only
python scripts/run_conformance.py [name]          # golden-trace diff (all, or one test by name)
python tools/gui/server.py                        # interactive simulator -> http://127.0.0.1:8080
python scripts/run_wave.py tests/conformance/t18_slow_echo.asm    # simulate + open GTKWave
python scripts/make_timing_diagrams.py            # regenerate doc/img/*.svg
python scripts/perf_report.py                     # cycles / CPI / hazard profile -> build/perf/
python scripts/synth_report.py --seeds 5          # yosys + nextpnr-ecp5 -> build/synth/
python scripts/mutation_check.py                  # 17 injected bugs
python scripts/gen_random_tests.py --seeds 9 10   # more random conformance programs
```

(On Linux, `make all`, `make gui`, `make wave ASM=…`, `make perf`, `make synth` and so on do the same.)

### The interactive simulator (`tools/gui/`)

`python tools/gui/server.py` opens **http://127.0.0.1:8080**. It uses the Python standard library only, needs no internet, and listens on localhost only.

1. Choose an example program or type your own in the editor (the same syntax as `dsd8asm.py`), set the slide switches and buttons, and press **Assemble & Simulate** (Ctrl+Enter).
2. The server assembles the program, runs the golden model, and **simulates the real `rtl/` with Icarus Verilog** (`sim/gui_harness.v`, one probe line per clock cycle).
3. The page replays that RTL run in real time. **Run/Pause** (Space), **step one cycle** (→), **step one instruction** (Shift+→), **step back** (←), a speed slider from 1 to 10,000 cycles/s, and breakpoints set by clicking a listing row.
4. What you see per cycle:
   * the datapath with active wires animated (cyan = data moving, amber = state committed at the next edge, red = I/O stall);
   * the FSM state, every control signal, PC/IR/disassembly, R0–R7 (with the pending write shown in the commit cycle) and the ZNCV flags;
   * LEDs and the 7-segment display;
   * a live waveform: click it to jump to a cycle, and zoom with + / −;
   * the 256-byte data memory (orange = written this cycle, outline = address on the bus);
   * the retire trace with a ✓/✗ per line against the golden model, plus a header pill saying **MATCHES golden** or where it first differs.
5. **GTKWave** opens the same run's VCD with a prepared signal list. **VCD** downloads it.

URL shortcut for demos: `http://127.0.0.1:8080/?program=t18_slow_echo&cycle=11` loads, simulates and jumps to cycle 11.

---

## 14. Files added or changed

| Path | What |
|---|---|
| `rtl/*.v` | the baseline implementation (all 11 modules) |
| `tb/tb_alu.v`, `tb_register_file.v`, `tb_prog_counter.v`, `tb_instr_decoder.v`, `tb_flags_reg.v`, `tb_data_memory.v`, `tb_control_unit.v`, `tb_io_bus.v`, `tb_dsd8_system.v` | self-checking testbenches |
| `tb/tb_alu_example.v` | one-line Verilog-2005 fix (bug #3) |
| `tests/conformance/t01…t24*.asm`, `rand_s001…008.asm` | directed and random conformance programs |
| `sim/gui_harness.v`, `sim/perf_harness.v` | probe harness (GUI/GTKWave/diagrams) and port-only cycle counter |
| `tools/gui/server.py`, `index.html`, `dsd8_rtlsim.py` | the localhost interactive simulator |
| `scripts/run_all.py`, `run_wave.py`, `make_timing_diagrams.py`, `perf_report.py`, `synth_report.py`, `mutation_check.py`, `gen_random_tests.py` | tooling |
| `scripts/run_conformance.py`, `run_unit_tests.py` | Windows / parameter-override fixes (bugs #1, #2, #4), timeouts, `--fail-fast` |
| `doc/baseline_report.md` (this file), `doc/baseline_vs_pipeline.md`, `doc/img/*.svg` | reports and generated timing diagrams |
