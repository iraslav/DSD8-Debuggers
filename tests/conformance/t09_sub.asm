; t09_sub.asm -- SUB corners; C = 1 means NO borrow (a >= b unsigned)
        LDI R1, 0x01
        LDI R2, 0xFF
        LDI R3, 0x80
        LDI R4, 0x7F
        SUB R5, R1, R1      ; 01-01 = 00 : Z C      1010
        SUB R5, R1, R2      ; 01-FF = 02 : borrow   0000
        SUB R5, R3, R1      ; 80-01 = 7F : C V      0011
        SUB R5, R0, R1      ; 00-01 = FF : N        0100
        SUB R5, R4, R2      ; 7F-FF = 80 : N V      0101
        SUB R5, R2, R4      ; FF-7F = 80 : N C      0110
        SUB R5, R4, R3      ; 7F-80 = FF : N V      0101
        SUB R5, R3, R4      ; 80-7F = 01 : C V      0011
        SUB R5, R0, R0      ; 00-00 = 00 : Z C      1010
        LDI R6, 0x05
        LDI R7, 0x03
        SUB R5, R6, R7      ; 05-03 = 02 : C        0010
        SUB R5, R7, R6      ; 03-05 = FE : N        0100
        SUB R6, R6, R6      ; aliasing: 00          1010
        HLT
