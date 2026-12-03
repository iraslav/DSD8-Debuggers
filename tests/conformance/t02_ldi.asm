; t02_ldi.asm -- LDI into every register, corner immediates
; Expect: R0..R7 = FF 01 7F 80 FF A5 5A C3 ; flags never change (0000).
        LDI R0, 0x00
        LDI R1, 0x01
        LDI R2, 0x7F
        LDI R3, 0x80
        LDI R4, 0xFF
        LDI R5, 0xA5
        LDI R6, 0x5A
        LDI R7, 0x3C
        LDI R7, 0b11000011  ; overwrite, binary literal
        LDI R0, 255         ; decimal literal
        HLT
