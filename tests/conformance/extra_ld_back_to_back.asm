        LDI R1, 0x20
        LDI R2, 0x30
        LDI R3, 0x08
        ST [R1], R3
        LDI R3, 0x09
        ST [R2], R3
        LD R5, [R1]
        LD R6, [R2]
        ADD R7, R5, R6
        HLT
