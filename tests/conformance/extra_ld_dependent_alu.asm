        LDI R1, 0x20
        LDI R2, 0x03
        ST [R1], R2
        LD R3, [R1]
        ADD R4, R3, R2
        HLT
