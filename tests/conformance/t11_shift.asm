; t11_shift.asm -- SHL (C = old bit 7) and LOGICAL SHR (C = old bit 0, 0 into bit 7)
        LDI R1, 0x80
        SHR R2, R1          ; 80>>1 = 40 (NOT C0)   0000
        SHL R2, R1          ; 80<<1 = 00 : Z C      1010
        LDI R1, 0x81
        SHR R2, R1          ; 81>>1 = 40 : C        0010
        SHL R2, R1          ; 81<<1 = 02 : C        0010
        LDI R1, 0x01
        SHR R2, R1          ; 01>>1 = 00 : Z C      1010
        SHL R2, R1          ; 01<<1 = 02            0000
        LDI R1, 0xFF
        SHR R2, R1          ; 7F : C                0010
        SHL R2, R1          ; FE : N C              0110
        LDI R1, 0x40
        SHL R2, R1          ; 80 : N                0100
        SHR R2, R0          ; 00 : Z                1000
        LDI R7, 0x80
        ADD R7, R7, R7      ; Z C V = 1011
        LDI R1, 0x7F
        SHL R2, R1          ; SHL clears V: FE N    0100
        SHR R3, R3          ; rd == rs1 (R3 = 0)
        LDI R3, 0xC3
        SHR R3, R3          ; 61 : C
        SHL R3, R3          ; C2
        HLT
