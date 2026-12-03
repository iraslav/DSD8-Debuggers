; t20_all_registers.asm -- every register in every operand position
        LDI R0, 1
        LDI R1, 2
        LDI R2, 3
        LDI R3, 4
        LDI R4, 5
        LDI R5, 6
        LDI R6, 7
        LDI R7, 8
        ADD R0, R1, R2
        ADD R1, R2, R3
        ADD R2, R3, R4
        ADD R3, R4, R5
        ADD R4, R5, R6
        ADD R5, R6, R7
        ADD R6, R7, R0
        ADD R7, R0, R1
        XOR R0, R7, R6
        XOR R1, R6, R5
        XOR R2, R5, R4
        XOR R3, R4, R3
        XOR R4, R3, R2
        XOR R5, R2, R1
        XOR R6, R1, R0
        XOR R7, R0, R7
        HLT
