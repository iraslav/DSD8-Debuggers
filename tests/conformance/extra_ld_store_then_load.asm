        LDI R4, 0x20
        LDI R1, 0x08
        ST [R4], R1
        LD R5, [R4]
        HLT
