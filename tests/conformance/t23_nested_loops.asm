; t23_nested_loops.asm -- 16 x 16 nested count (backward branches, long run)
        LDI R1, 16
        LDI R2, 1
        LDI R5, 0
OUTER:  LDI R3, 16
INNER:  ADD R5, R5, R2
        SUB R3, R3, R2
        BNE INNER
        SUB R1, R1, R2
        BNE OUTER
        OUT 0x02, R5        ; 256 wraps to 00
        HLT
