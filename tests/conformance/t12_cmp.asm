; t12_cmp.asm -- CMP sets flags only; it never writes a register
        LDI R1, 0x05
        LDI R2, 0x03
        LDI R3, 0x80
        LDI R4, 0x7F
        CMP R1, R2          ; 5 vs 3 : C            0010
        CMP R2, R1          ; 3 vs 5 : N            0100
        CMP R1, R1          ; equal  : Z C          1010
        CMP R3, R4          ; 80 vs 7F : C V        0011
        CMP R4, R3          ; 7F vs 80 : N V        0101
        CMP R0, R0          ; 0 vs 0 : Z C          1010
        CMP R0, R1          ; 0 vs 5 : N            0100
        ADD R5, R1, R2      ; R5 = 08 (CMP left every register alone)
        CMP R5, R5
        HLT
