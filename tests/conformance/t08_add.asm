; t08_add.asm -- ADD flag corners (Section 2.3)
        LDI R1, 0x7F
        LDI R2, 0x01
        ADD R3, R1, R2      ; 7F+01 = 80 : N V      0101
        LDI R4, 0xFF
        ADD R5, R4, R2      ; FF+01 = 00 : Z C      1010
        LDI R6, 0x80
        ADD R7, R6, R6      ; 80+80 = 00 : Z C V    1011
        ADD R7, R0, R0      ; 00+00 = 00 : Z        1000
        ADD R7, R4, R4      ; FF+FF = FE : N C      0110
        ADD R7, R6, R4      ; 80+FF = 7F : C V      0011
        ADD R7, R1, R1      ; 7F+7F = FE : N V      0101
        LDI R1, 0x05
        LDI R2, 0x03
        ADD R7, R1, R2      ; 05+03 = 08            0000
        ADD R1, R1, R1      ; aliasing rd=rs1=rs2 : 0A
        ADD R2, R2, R1      ; rd=rs1 : 0D
        HLT
