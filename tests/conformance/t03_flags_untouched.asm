; t03_flags_untouched.asm -- only the 8 ALU ops write flags
; Set ZNCV with ALU ops, then show LDI / LD / ST / IN / OUT / NOP / JMP /
; Bcc (not taken) / HLT leave them alone.
        LDI R1, 0x80
        LDI R2, 0x01
        SUB R3, R1, R2      ; 80-01 = 7F : C V -> 0011
        LDI R4, 0x00        ; LDI writes 0: Z must NOT become 1
        LD  R5, [R4]        ; LD of 0x00: flags unchanged
        ST  [R4], R1
        IN  R6, 0x00        ; switches = 0: flags unchanged
        OUT 0x02, R6
        NOP
        JMP NEXT
NEXT:   BEQ NEXT            ; Z=0: not taken, flags unchanged
        ADD R3, R1, R1      ; 80+80 = 00 : Z C V -> 1011
        LDI R7, 0x99
        LD  R7, [R4]        ; loads 0x80
        HLT                 ; flags still 1011
