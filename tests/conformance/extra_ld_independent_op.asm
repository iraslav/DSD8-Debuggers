        LDI R1, 0x20
        LDI R2, 0x08
        ST [R1], R2
        LD R3, [R1]
        LDI R4, 0x44
        ADD R5, R3, R4
        HLT
