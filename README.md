# DSD-8 Processor

<p align="center">
  <h1 align="center">⚡ DSD-8 PROCESSOR</h1>
  <h3 align="center">Baseline vs 3-Stage Pipelined Architecture</h3>
  <p align="center">
    <b>A Measured Comparison of Multi-Cycle and Pipelined CPU Architectures</b>
  </p>
</p>

<p align="center">
  <img src="https://img.shields.io/badge/Language-Verilog-blue?style=for-the-badge&logo=verilog" />
  <img src="https://img.shields.io/badge/Processor-8--Bit-purple?style=for-the-badge" />
  <img src="https://img.shields.io/badge/Pipeline-3--Stage-blueviolet?style=for-the-badge" />
  <img src="https://img.shields.io/badge/Verification-Passed-brightgreen?style=for-the-badge" />
</p>

---

## 📌 Project Overview

This repository implements the same 8-bit DSD-8 processor in two ways: a simple **baseline** that completes one instruction at a time, and a **3-stage pipeline** that overlaps instructions.

Both execute the same programs and produce identical architectural retire traces.

This page is the project report and results summary; the commands at the end are optional ways to reproduce the measurements.

## 📚 Table of Contents

- [Team](#-team)
- [Project Implementation Gantt Chart](#-project-implementation-gantt-chart)
- [Tools and Documentation](#-tools-and-documentation)
- [Shared Processor Model](#-shared-processor-model)
- [Project at a Glance](#-project-at-a-glance)
- [Architecture](#-architecture)
- [Interactive GUI](#-interactive-gui)
- [Instruction Timing](#-instruction-timing)
- [Measured Performance](#-measured-performance)
- [Synthesis and Timing](#-synthesis-and-timing)
- [Verification](#-verification)
- [Explore the Repository](#-explore-the-repository)
- [Run or Reproduce Results](#-optional-run-or-reproduce-the-results)
- [Detailed Reports](#-detailed-reports)
- [References](#-references)
- [Project Demonstration Video](#-project-demonstration-video)

---

## 👥 Team

**Team DSD8-Debuggers** built a 3-stage pipelined version of the baseline processor. Each member owned one part of the design and its testbenches.

### Member 1 — Program Counter and Instruction Decode

<p align="center">
  <img src="doc/img/Member1.jpg" width="110" />
</p>

**[@Muskan-hue850](https://github.com/Muskan-hue850)**

Built the 9-bit program counter (reset, increment, branch-load, hold), the instruction memory fetch, and the decoder that splits each 16-bit instruction into opcode, register, immediate, address, condition and I/O fields.

**Files:** `prog_counter.v`, `instr_memory.v`, `instr_decoder.v`

### Member 2 — ALU, Registers, and Flags

<p align="center">
  <img src="doc/img/Member2.jpeg" width="110" />
</p>

**[@Naveedrajput804](https://github.com/Naveedrajput804)**

Built the ALU (arithmetic, logic, shift, compare), the register file, and the flags register that generates and stores Z, N, C and V.

**Files:** `alu.v`, `register_file.v`, `flags_reg.v`

### Member 3 — Control, Data Memory, and I/O

<p align="center">
  <img src="doc/img/Member3.png" width="110" />
</p>

**[@AliHyder-rgb](https://github.com/AliHyder-rgb)**

Built the control unit (branches, stalls, halt), the data memory (load and store), and the I/O bus with the `io_ready` handshake.

**Files:** `control_unit.v`, `data_memory.v`, `io_bus.v`

---

## 📅 Project Implementation Gantt Chart

![Project Implementation Gantt Chart](doc/img/gantt_chart.png)

The following Gantt chart illustrates the estimated project development schedule, including requirements and verification planning, module RTL implementation, baseline integration, conformance testing, pipeline development, hazard verification, performance comparison, and documentation.

The week numbers represent estimated project periods and should be adjusted according to the team's actual development log.

---

## 🛠️ Tools and Documentation

The project uses the following tools and documentation resources:

7. YosysHQ, "OSS CAD Suite," <https://github.com/YosysHQ/oss-cad-suite-build>.
8. S. Williams and the Icarus Verilog Development Team, "Icarus Verilog Documentation," <https://steveicarus.github.io/iverilog/>.
9. YosysHQ, "Yosys Documentation," <https://yosyshq.readthedocs.io/projects/yosys/en/latest/>.
10. Veripool, "Verilator User Guide," <https://verilator.org/guide/latest/>.
11. GTKWave Project, "GTKWave," <https://gtkwave.sourceforge.net/>.
12. YosysHQ, "nextpnr: FPGA Place-and-Route Tool," <https://github.com/YosysHQ/nextpnr>.
13. Microsoft Corporation, "Visual Studio Code Documentation," <https://code.visualstudio.com/docs>.
14. EDA Playground, <https://www.edaplayground.com/>.
15. Siemens EDA, "Questa and ModelSim HDL Simulators," <https://eda.sw.siemens.com/en-US/ic/modelsim/>.

---

## 🧩 Shared Processor Model

Both cores implement the same DSD-8 ISA and interfaces:

- 16-bit instructions and an 8-bit data path
- 8 general-purpose 8-bit registers
- 9-bit program counter and up to 512 instruction words
- 256-byte data memory
- Z, N, C, V condition flags; conditional branches; memory and I/O instructions
- A common retire interface used to compare completed instructions and their effects

The main datapath components are the PC, instruction memory, decoder, register file, ALU, data memory, flags register, I/O bus, and control unit.

The [CPU integration module](rtl/dsd8_cpu.v) connects them in the pipeline; the baseline counterpart is [here](rtl_baseline/dsd8_cpu.v).

---

## 📊 Project at a Glance

<p align="center">
  <img src="https://img.shields.io/badge/Baseline%20CPI-3.168-orange?style=for-the-badge" />
  <img src="https://img.shields.io/badge/Pipeline%20CPI-1.340-brightgreen?style=for-the-badge" />
  <img src="https://img.shields.io/badge/Speedup-2.23x-blue?style=for-the-badge" />
</p>

| Metric | Baseline | 3-Stage Pipeline |
|---|---:|---:|
| RTL directory | [`rtl_baseline/`](rtl_baseline/) | [`rtl/`](rtl/) |
| Organization | FETCH → EXECUTE → WRITEBACK | IF → EX → WB, overlapped |
| Instructions in flight | 1 | Up to 3 |
| CPI, 13 measured benchmarks | 3.168 | **1.340** |
| Cycles for 3,084 instructions | 9,769 | **4,132** |
| Execution time, all benchmarks | 108.15 µs | **48.59 µs** |
| ECP5-25F Fmax, median of 5 seeds | **90.3 MHz** | 85.0 MHz |
| ECP5 LUT4 / flip-flops | 647 / 81 | 803 / 166 |
| Golden-trace conformance | 34 / 34 | 34 / 34 |

> **🏆 Key Result:** The pipeline uses **2.36× fewer cycles** and completes the benchmark set **2.23× faster** in measured time. It uses 24% more LUT4s and has a 5.9% lower maximum clock frequency. Both cores preserve the same instruction behavior.

---

## 🏗️ Architecture

![Side-by-side DSD-8 baseline and pipeline architecture](doc/img/dsd8_architecture.png)

### Baseline Datapath Architecture

The baseline reuses the datapath sequentially. The PC stays on the current instruction during FETCH, EXECUTE, and WRITEBACK; the WRITEBACK edge commits the result and advances the PC. Instruction memory and the I/O bus are external to the CPU core.

![Baseline datapath architecture PNG](doc/img/dsd8_baseline_datapath.png)

```mermaid
flowchart LR
    PC["prog_counter<br/>9-bit PC"] -->|imem_addr| IMEM["instr_memory<br/>512 × 16<br/>external"]
    IMEM -->|imem_data / current instruction| DEC["instr_decoder"]
    DEC -->|register selects| RF["register_file<br/>8 × 8"]
    RF -->|operands| ALU["alu"]
    ALU -->|result| WBM{{"write-back mux"}}
    DEC -->|imm8| WBM
    RF -->|address / store data| DMEM["data_memory<br/>256 × 8"]
    DMEM -->|load data| WBM
    IO["io_bus<br/>external"] -->|io_rdata| WBM
    WBM -->|write data| RF
    ALU -->|Z, N, C, V| FLAGS["flags_reg"]
    FLAGS --> CU["control_unit<br/>FETCH / EXECUTE / WRITEBACK FSM"]
    DEC -->|opcode / condition| CU
    DEC -->|branch address| PC
    CU -->|PC, register, memory, I/O enables| PC
    RF -->|I/O write data| IO
    DEC -->|port / direction| IO
    IO -->|io_ready| CU
```

### Pipeline Datapath Architecture

The pipeline puts IF/EX and EX/WB registers between stages. In EX, register and flag bypass paths forward results from the previous instruction. The controller handles branch redirects, I/O stalls, bubbles, and HLT.

![Pipeline datapath architecture PNG](doc/img/dsd8_pipeline_datapath.png)

```mermaid
flowchart LR
    subgraph IF["IF: fetch"]
        PC["prog_counter"] -->|imem_addr| IMEM["instr_memory<br/>external"]
    end
    IMEM -->|imem_data| IFEX[["IF/EX register<br/>pc_x, ir_x"]]

    subgraph EX["EX: decode and execute"]
        DEC["instr_decoder"] --> RF1["register_file<br/>read ports"]
        RF1 --> MA{{"bypass A"}}
        RF1 --> MB{{"bypass B"}}
        MA -->|operand A| ALU["alu"]
        MB -->|operand B| ALU
        MA -->|address| DMEM["data_memory<br/>store commits in EX"]
        MB -->|store data| DMEM
        ALU --> WBM{{"write-back mux"}}
        DMEM --> WBM
        DEC -->|imm8| WBM
        IO["io_bus<br/>external"] -->|io_rdata| WBM
        MB -->|io_wdata| IO
        BR["branch condition test"]
    end
    IFEX --> DEC
    WBM -->|write data| EXWB[["EX/WB register<br/>pc_w, ir_w, result, flags"]]
    ALU -->|Z, N, C, V| EXWB

    subgraph WB["WB: write back and retire"]
        RF2["register_file<br/>write port"]
        FLAGS["flags_reg"]
        RET["retire_* trace"]
    end
    EXWB --> RF2
    EXWB --> FLAGS
    EXWB --> RET
    EXWB -. "register bypass" .-> MA
    EXWB -. "register bypass" .-> MB
    EXWB -. "flag bypass" .-> BR
    BR -. "taken branch / HLT redirect" .-> PC
    IO -->|io_ready| CU["pipeline control<br/>valid bits, stall, flush"]
    CU --> BR
    CU -. "PC enable / redirect" .-> PC
    CU -. "stall / flush" .-> IFEX
    CU -. "valid / commit controls" .-> EXWB
```

### Baseline: Multi-Cycle, One Instruction at a Time

The baseline control unit is a three-state FSM:

1. **FETCH** — the PC selects an instruction from instruction memory.
2. **EXECUTE** — the instruction is decoded; operands are read and the ALU, memory, or branch logic produces the required result.
3. **WRITEBACK** — the result and other effects are committed, the instruction retires, and the PC advances.

The next instruction starts after the current one completes. A normal instruction takes 3 cycles; IN/OUT can take additional cycles while the peripheral is not ready. HLT retires and leaves the core halted. The FSM is implemented in [`rtl_baseline/control_unit.v`](rtl_baseline/control_unit.v).

### Pipeline: Overlap the Work

The pipeline divides work into **IF** (fetch), **EX** (decode and execute), and **WB** (register/flags writeback and retire). Pipeline registers separate the stages. While one instruction executes, a younger one can be fetched and an older one can be written back.

After its initial fill, the pipeline can retire up to one instruction per cycle. WB→EX forwarding handles register and flag dependencies without dependency stalls. A taken branch squashes the wrong-path fetch; a slow I/O operation holds the earlier stages until the peripheral is ready. The controller also stops fetching and squashes younger work when HLT is reached.

| Hazard or Event | Pipeline Handling |
|---|---|
| Register dependency (RAW) | WB→EX register forwarding; 0 stall cycles |
| Flag dependency before a branch | WB→EX flag forwarding; 0 stall cycles |
| Taken JMP / conditional branch | Redirect PC and flush one wrong-path instruction |
| I/O peripheral not ready | Hold IF and EX; let older work in WB complete |
| HLT | Stop fetching, discard younger work, halt after the HLT retires |

---

## 🖥️ Interactive GUI

These screenshots show the simulator running the same multiply program on both cores. The pipeline view also shows the branch flush, forwarding, and stage occupancy; the baseline view shows its three-state control FSM.

| Baseline GUI | 3-Stage Pipeline GUI |
|---|---|
| ![Baseline simulator GUI](doc/img/gui_baseline.png) | ![Pipeline simulator GUI](doc/img/gui_pipeline_branch.png) |

The pipeline GUI can also display an I/O wait, where IF and EX are held while the peripheral is not ready:

![Pipeline GUI during an I/O stall](doc/img/gui_pipeline_stall.png)

### Instruction Timing

The diagrams below show the baseline's sequential execution and the pipeline's fill and steady-state behavior.

| Baseline: One Instruction at a Time | Pipeline: Stages Overlap |
|---|---|
| ![Baseline instruction timing](doc/img/baseline_simple_waveform.svg) | ![Pipeline fill and retire timing](doc/img/pipeline_simple_waveform.svg) |

---

## 📈 Measured Performance

The comparison uses **13 benchmarks and 3,084 retired instructions**, including multiply, popcount, memory fill, bubble sort, Fibonacci, nested loops, RAW dependencies, SLOW_ECHO I/O, and constrained-random programs.

Both cores use the same programs, peripheral models, correctness check, and cycle-counting harness. A performance run counts only when its trace matches the golden model.

![Cycle comparison for a representative multiply benchmark](doc/img/retire_rate_chart_add.svg)

### Where the Cycles Go

| Component | Baseline | Pipeline |
|---|---:|---:|
| Useful instruction work | 9,252 cycles (3 per instruction) | 3,084 cycles (1 per instruction) |
| Pipeline fill | — | 26 cycles |
| Taken-branch flushes | — | 513 cycles |
| Register/flag dependency stalls | Not applicable | **0** (handled by forwarding) |
| I/O wait cycles | 517 | 509 |
| **Total** | **9,769** | **4,132** |

![Pipeline occupancy and forwarding for a multiply loop](doc/img/pipeline_occupancy_add.svg)

The pipeline's remaining cycle overhead comes primarily from taken-branch flushes and peripheral waits. It improves throughput rather than clock frequency: the bypass muxes add logic to an execute path already dominated by the data-memory read.

---

## ⚙️ Synthesis and Timing

We synthesized both cores for the **Lattice ECP5-25F FPGA** to compare their hardware cost and speed. Only the **processor core** is synthesized. The instruction memory and the I/O bus are external to the core, so they are not counted.

**Tool flow:** Yosys for synthesis, then nextpnr-ecp5 for place-and-route and timing. Run it with `make synth` (script: `scripts/synth_report.py`, 5 seeds). The reports are in [doc/synth/](doc/synth/).

| Metric | Baseline | Pipeline | Difference |
|---|---:|---:|---:|
| LUT4 | 647 | 803 | +24% |
| Flip-flops | 81 | 166 | +105% |
| Fmax | 90.3 MHz | 85.0 MHz | −5.9% |
| Measured total runtime | 108.15 µs | 48.59 µs | **2.23× faster** |

### What Each Metric Means

| Metric | Meaning | Where It Comes From |
|---|---|---|
| **LUT4** | Number of 4-input look-up tables, the FPGA's basic logic blocks. It shows how much logic the design uses. | Yosys resource report (`ecp5_stat.txt`) |
| **Flip-flops** | Number of 1-bit storage elements (registers). | Yosys resource report (`ecp5_stat.txt`) |
| **Fmax** | Highest clock frequency at which the design still meets timing. It is set by the slowest path (the critical path). | nextpnr-ecp5 timing report. We run **5 place-and-route seeds** and report the **median**. |
| **Total runtime** | Time to run the benchmark programs = clock cycles ÷ Fmax. | Cycles from simulation, Fmax from the row above |
| **Difference** | (Pipeline − Baseline) ÷ Baseline. For runtime: Baseline ÷ Pipeline. | Calculated |

**Why five seeds and the median?** Place-and-route is randomized, so Fmax changes slightly from run to run. The median of five seeds is a stable number that one lucky or unlucky run cannot distort.

### Why the Pipeline Numbers Look Like This

- **More flip-flops (+105%):** the pipeline adds the IF/EX and EX/WB pipeline registers that hold each instruction between stages.
- **More LUTs (+24%):** the forwarding (bypass) multiplexers, the flag forwarding, and the flush/stall control logic.
- **Slightly lower Fmax (−5.9%):** the EX stage now also contains the bypass multiplexers and the branch redirect, which lengthens the critical path.
- **Still 2.23× faster overall:** the pipeline needs far fewer clock cycles (about 1 cycle per instruction instead of 3), and this gain is much larger than the small drop in clock frequency.

```text
speedup = (baseline cycles / pipeline cycles) × (pipeline Fmax / baseline Fmax)
```

---

## 🧪 Verification

Correctness is checked at several levels rather than inferred from performance alone:

| Check | Baseline | Pipeline |
|---|---:|---:|
| Lint | Clean | Clean |
| Unit and system testbenches | 10 / 10 pass | 10 / 10 pass |
| Conformance against golden traces | 34 / 34 pass | 34 / 34 pass |
| System-level reference-model runs | 45 programs, 10,304 instructions, 0 mismatches | 45 programs, 10,304 instructions, 0 mismatches |
| Mutation testing | 17 / 17 injected bugs detected | 24 / 24 injected bugs detected |

The system testbench checks all retire fields and architectural state against an independent ISA model. Pipeline-specific checks also cover forwarding, branch flushes, I/O stalls, HLT behavior, and exact retire timing.

---

## 🗂️ Explore the Repository

| Path | Purpose |
|---|---|
| [`rtl/`](rtl/) | Main 3-stage pipelined processor RTL |
| [`rtl_baseline/`](rtl_baseline/) | Multi-cycle baseline RTL |
| [`tb/`](tb/) | Unit, conformance, and system testbenches |
| [`tests/conformance/`](tests/conformance/) | Assembly programs used for conformance and benchmarking |
| [`sim/`](sim/) | Peripheral models and simulation harnesses |
| [`tools/`](tools/) | DSD-8 assembler, reference simulator, and interactive GUI |
| [`scripts/`](scripts/) | Lint, test, comparison, synthesis, and diagram-generation scripts |
| [`doc/img/`](doc/img/) | Architecture, timing, occupancy, and GUI images |
| [`doc/`](doc/) | Detailed design and verification reports |

---

## ▶️ Optional: Run or Reproduce the Results

The report above can be read without installing tools or running the processor. To execute the checks or regenerate measurements, use Python 3 and the OSS CAD Suite tools: Icarus Verilog, Verilator, Yosys, GTKWave, and nextpnr-ecp5 (the latter two extras are for synthesis/Fmax).

```powershell
python scripts/run_all.py
python scripts/compare_cores.py --no-synth
python tools/gui/server.py
```

The interactive simulator is available at `http://127.0.0.1:8080/` for the pipeline and `http://127.0.0.1:8080/baseline` for the baseline.

For full Windows setup, waveforms, GUI controls, and troubleshooting, see [`HOW_TO_RUN.md`](HOW_TO_RUN.md).

---

## 📄 Detailed Reports

This README consolidates the key architecture, benchmark, and verification results for the repository landing page. The full supporting reports remain available for implementation details and additional measurements:

- [Baseline design and verification report](doc/baseline_report.md)
- [Pipeline design and verification report](doc/pipeline_design_report.md)
- [Baseline versus pipeline measured comparison](doc/baseline_vs_pipeline.md)
- [How to run tests, view waveforms, and use the GUI](HOW_TO_RUN.md)

---

## 📚 References

### Project Documents

1. DSD8-Debuggers, "Baseline Design and Verification Report," [doc/baseline_report.md](doc/baseline_report.md).
2. DSD8-Debuggers, "3-Stage Pipeline: Implementation and Verification," [doc/pipeline_design_report.md](doc/pipeline_design_report.md).
3. DSD8-Debuggers, "Baseline versus Pipeline Measured Comparison," [doc/baseline_vs_pipeline.md](doc/baseline_vs_pipeline.md).
4. DSD8-Debuggers, "How to Run the DSD-8 Project," [HOW_TO_RUN.md](HOW_TO_RUN.md).
5. DSD8-Debuggers, "DSD-8 Project Work Split," [PROJECT_DIVISION.md](PROJECT_DIVISION.md).
6. DSD8-Debuggers, "Contribution and Development Workflow," [CONTRIBUTING.md](CONTRIBUTING.md).

---

## 🎥 Project Demonstration Video

The following video demonstrates the DSD-8 processor project, including system architecture, baseline and 3-stage pipelined implementation, module integration, simulation results, testbench verification, timing diagrams, and performance comparison.

<p align="center">
  <a href="https://drive.google.com/file/d/1RanCVU3bnf4VMgKa3cOX0cszhhqV-ZGZ/view?usp=sharing">
    <img src="https://img.shields.io/badge/▶_Watch_Project_Demonstration_Video-Google_Drive-4285F4?style=for-the-badge&logo=googledrive&logoColor=white" />
  </a>
</p>

**Video Duration:** 5–10 Minutes

The video is hosted on Google Drive for easy access and viewing.

