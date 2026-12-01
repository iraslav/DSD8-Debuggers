# Member 1: Program Counter and Instruction Decode

This page explains three modules in simple terms:

- `rtl/prog_counter.v` chooses the address of the next instruction.
- `rtl/instr_memory.v` returns the instruction stored at that address.
- `rtl/instr_decoder.v` splits the instruction into fields for the CPU.

These modules help the CPU find and understand instructions. Other CPU
modules use the decoded fields to execute them.

## How instruction fetch works

![Diagram showing the program counter, instruction memory, IF/EX register, decoder, CPU control, and branch-address feedback.](member1_fetch_decode.svg)

1. The program counter (PC) gives the instruction memory a 9-bit address.
2. The instruction memory returns a 16-bit instruction.
3. In the pipeline design, the fetched PC and instruction are held in the
   IF/EX pipeline register before decode.
4. The decoder exposes the instruction's fields to the CPU.
5. For a jump or taken branch, control can send a new address back to the PC.

The IF/EX register and control logic are shown to explain how Member 1's
modules connect to the rest of the CPU; they are shared integration work.

## Program counter choices

![Flowchart showing synchronous reset, PC hold, branch address load, and PC increment choices.](member1_pc_choices.svg)

The PC is 9 bits wide, so it addresses 512 instruction locations, from
`0x000` to `0x1FF`.

| Condition at a clock edge | Next PC |
|---|---|
| Active-low reset is asserted | `0x000` |
| `pc_en` is low | Keep the current PC |
| `pc_en` is high and `pc_load` is high | Load `branch_addr` |
| `pc_en` is high and `pc_load` is low | Add 1 to the current PC |

The counter wraps naturally: after `0x1FF`, adding 1 gives `0x000`.

## Instruction bit fields

![Diagram of the 16-bit instruction word and the overlapping fields exposed by the decoder.](member1_instruction_fields.svg)

The instruction is 16 bits wide. The decoder uses direct bit slices. Some
outputs overlap because different instruction types use the same bits for
different purposes. The opcode tells the rest of the CPU which field matters.

Example: `LDI R1, 5` has the instruction word `0x1205`.

- `opcode = 1` means LDI.
- `rd = 1` selects R1.
- `imm8 = 5` is the value to load.

## Quick file guide

| File | Main job |
|---|---|
| `rtl/prog_counter.v` | Reset, hold, increment, or load a new instruction address |
| `rtl/instr_memory.v` | Read a 16-bit instruction from a 512-word image |
| `rtl/instr_decoder.v` | Expose the bit fields used by the CPU |

## Related tests

- `tb/tb_prog_counter.v` checks reset, hold, increment, branch load, and wrap.
- `tb/tb_instr_decoder.v` checks that instruction bits reach the right outputs.
- `tb/tb_instr_memory.v`, when present, checks instruction image reads.
