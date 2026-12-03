; t22_fibonacci.asm -- integration: Fibonacci terms into DMEM[0x00..]
; until the 8-bit sum carries out (BCS); LEDs = 233 (0xE9).
        LDI R1, 0
        LDI R2, 1
        LDI R4, 0
        LDI R5, 1
        ST  [R4], R1
        ADD R4, R4, R5
        ST  [R4], R2
LOOP:   ADD R3, R1, R2
        BCS DONE
        ADD R4, R4, R5
        ST  [R4], R3
        MOV R1, R2
        MOV R2, R3
        JMP LOOP
DONE:   OUT 0x02, R2
        HLT
