; t07_mem_fill.asm -- write a pattern to 32 consecutive bytes then sum them
        LDI R1, 0xE0        ; pointer (E0..FF)
        LDI R2, 1           ; increment
        LDI R3, 0           ; data value
        LDI R4, 0x00        ; end marker (pointer wraps FF -> 00)
FILL:   ADD R3, R3, R2      ; data 1,2,3...
        ST  [R1], R3
        ADD R1, R1, R2
        CMP R1, R4
        BNE FILL
        LDI R1, 0xE0
        LDI R5, 0           ; sum
SUM:    LD  R6, [R1]
        ADD R5, R5, R6
        ADD R1, R1, R2
        CMP R1, R4
        BNE SUM
        OUT 0x02, R5        ; 1+..+32 = 528 = 0x210 -> 0x10
        HLT
