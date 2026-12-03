; t06_st_ld.asm -- ST/LD round trips, edges and operand routing
; ST [rs1], rs2 : address from rs1 (bits 8:6), data from bits 11:9
        LDI R1, 0x10
        LDI R3, 0xA5
        ST  [R1], R3        ; DMEM[10] <- A5
        LD  R4, [R1]        ; R4 = A5
        LDI R1, 0xFF
        ST  [R1], R1        ; address reg == data reg: DMEM[FF] <- FF
        LD  R5, [R1]        ; R5 = FF
        LDI R1, 0x00
        LDI R2, 0x5A
        ST  [R1], R2        ; DMEM[00] <- 5A
        LD  R6, [R1]
        LDI R2, 0x3C
        ST  [R1], R2        ; overwrite DMEM[00] <- 3C
        LD  R6, [R1]
        LDI R1, 0x10
        LD  R7, [R1]        ; DMEM[10] still A5
        ST  [R0], R0        ; R0 = 0: DMEM[00] <- 00
        LD  R7, [R0]
        HLT
