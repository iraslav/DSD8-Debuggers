; t10_logic.asm -- AND / OR / XOR; they always clear C and V
        LDI R1, 0xA5
        LDI R2, 0x5A
        LDI R3, 0x80
        LDI R4, 0x01
        ADD R7, R3, R3      ; sets Z C V first      1011
        AND R5, R1, R2      ; A5&5A = 00 : Z        1000
        ADD R7, R3, R3      ; Z C V again
        OR  R5, R1, R2      ; A5|5A = FF : N        0100
        ADD R7, R3, R3
        XOR R5, R1, R2      ; A5^5A = FF : N        0100
        XOR R5, R1, R1      ; 00 : Z                1000
        AND R5, R1, R1      ; A5 : N                0100
        OR  R5, R4, R4      ; 01                    0000
        AND R5, R1, R4      ; 01                    0000
        OR  R5, R0, R0      ; 00 : Z                1000
        XOR R5, R3, R4      ; 81 : N                0100
        HLT
