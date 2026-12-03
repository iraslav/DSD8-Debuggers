; t21_bubble_sort.asm -- integration: store 8 bytes, bubble sort them
; ascending (unsigned) in DMEM[0x40..0x47]; LEDs = min, SEG_VALUE = max.
        LDI R1, 0x40
        LDI R2, 1
        LDI R3, 0x5A
        ST  [R1], R3
        ADD R1, R1, R2
        LDI R3, 0x03
        ST  [R1], R3
        ADD R1, R1, R2
        LDI R3, 0xFF
        ST  [R1], R3
        ADD R1, R1, R2
        LDI R3, 0x80
        ST  [R1], R3
        ADD R1, R1, R2
        LDI R3, 0x00
        ST  [R1], R3
        ADD R1, R1, R2
        LDI R3, 0x7F
        ST  [R1], R3
        ADD R1, R1, R2
        LDI R3, 0x3C
        ST  [R1], R3
        ADD R1, R1, R2
        LDI R3, 0x81
        ST  [R1], R3
        LDI R7, 7           ; passes
OUTER:  LDI R1, 0x40
        LDI R6, 0x47
INNER:  LD  R3, [R1]        ; a = M[i]
        ADD R5, R1, R2
        LD  R4, [R5]        ; b = M[i+1]
        CMP R4, R3          ; b >= a ?
        BCS NOSWAP
        ST  [R1], R4
        ST  [R5], R3
NOSWAP: ADD R1, R1, R2
        CMP R1, R6
        BNE INNER
        SUB R7, R7, R2
        BNE OUTER
        LDI R1, 0x40
        LD  R3, [R1]        ; min = 00
        OUT 0x02, R3
        LDI R1, 0x47
        LD  R4, [R1]        ; max = FF
        OUT 0x10, R4
        HLT
