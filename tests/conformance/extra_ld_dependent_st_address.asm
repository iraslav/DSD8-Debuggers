        LDI R1, 0x20
        LDI R2, 0x30
        ST [R1], R2
        LDI R4, 0xA5
        LD R3, [R1]
        ST [R3], R4
        LD R5, [R3]
        HLT
