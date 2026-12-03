; t05_ld_unwritten.asm -- R16: never-written data memory reads 0x00 (not X)
        LDI R1, 0x00
        LD  R2, [R1]        ; first address
        LDI R1, 0xFF
        LD  R3, [R1]        ; last address
        LDI R1, 0x80
        LD  R4, [R1]
        LDI R1, 0x7F
        LD  R5, [R1]
        LD  R1, [R1]        ; rd == address register
        HLT
