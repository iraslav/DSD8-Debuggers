# DSD-8 Project Work Split

This guide splits the project between three members. The main processor is
in `rtl/`. The `rtl_baseline/` folder contains the multi-cycle comparison
processor when it is included in the team's working copy.

## Member 1 — Muskan-hue850: Program Counter and Instruction Decode

### Main files

- `rtl/prog_counter.v`
- `rtl/instr_memory.v`
- `rtl/instr_decoder.v`
- `rtl_baseline/prog_counter.v` (if the baseline folder is part of the working copy)
- `rtl_baseline/instr_memory.v` (if the baseline folder is part of the working copy)
- `rtl_baseline/instr_decoder.v` (if the baseline folder is part of the working copy)

### Related tests

- `tb/tb_prog_counter.v`
- `tb/tb_instr_memory.v` (if present)
- `tb/tb_instr_decoder.v`

### Responsibilities

- Keep the 9-bit program counter reset, increment, branch-load, and hold
  behavior correct.
- Fetch 16-bit instructions from instruction memory.
- Split an instruction into opcode, register, immediate, address, condition,
  and I/O fields.
- Update and run the related tests when these modules change.

### Visual guide

See [Member 1: Program Counter and Instruction Decode](doc/simple/member1_fetch_decode.md)
for the fetch path, PC choices, instruction fields, and diagram descriptions.

## Member 2 — ALU, Registers, and Flags

### Main files

- `rtl/alu.v`
- `rtl/register_file.v`
- `rtl/flags_reg.v`
- Matching files under `rtl_baseline/`, if that folder is part of the
  working copy.

### Related tests

- `tb/tb_alu.v`
- `tb/tb_register_file.v`
- `tb/tb_flags_reg.v`

### Responsibilities

- Implement arithmetic, logic, shift, and compare operations.
- Keep register reads, writes, and reset behavior correct.
- Generate and store the Z, N, C, and V flags.
- Maintain tests for ALU edge cases and register/flag behavior.

## Member 3 — Control, Data Memory, and I/O

### Main files

- `rtl/control_unit.v`
- `rtl/data_memory.v`
- `rtl/io_bus.v`
- Matching files under `rtl_baseline/`, if that folder is part of the
  working copy.

### Related tests

- `tb/tb_control_unit.v`
- `tb/tb_data_memory.v`
- `tb/tb_io_bus.v`

### Responsibilities

- Control instruction flow, branches, stalls, and halt behavior.
- Keep data-memory load and store behavior correct.
- Handle I/O ports and the `io_ready` handshake.
- Maintain tests for control signals, memory, and I/O.

## Shared integration work

These files connect the modules. Coordinate changes with the whole team,
and choose one member to lead integration and ask the others to review.

- `rtl/dsd8_cpu.v` and `rtl/dsd8_top.v`
- `rtl_baseline/dsd8_cpu.v` and `rtl_baseline/dsd8_top.v`, if present
- `tb/tb_dsd8_system.v`
- Simulation harnesses and peripheral models under `sim/`

The supplied `tb/tb_dsd8.v` conformance harness should not be edited unless
the team agrees that a change is required.

## GitHub workflow

Each member should work on a separate branch and open a pull request. Add
only files changed for that task. Do not push directly to the instructor's
repository.

Example branch and push commands for Member 1:

```powershell
git checkout -b member-1-fetch-decode
git add rtl/prog_counter.v rtl/instr_memory.v rtl/instr_decoder.v
git add tb/tb_prog_counter.v tb/tb_instr_decoder.v
git commit -m "Implement program counter and instruction decode"
git push -u origin member-1-fetch-decode
```

Before opening a pull request, run the project checks when the tools are
available:

```powershell
python scripts/run_all.py
```

In the pull request, briefly describe the changes and list the tests that
were run. If a test could not be run, explain why.
