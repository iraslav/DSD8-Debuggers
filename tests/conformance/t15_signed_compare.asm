; t15_signed_compare.asm -- signed a < b is (N xor V) after CMP a, b
; min(a, b) signed for four pairs into DMEM[0..3]. There is no CALL, so
; each "call site" has its own copy of the comparison.
        LDI R7, 0
        LDI R6, 1
        LDI R1, 0x80        ; -128
        LDI R2, 0x7F        ; +127   -> min 80 (V=1 path)
        JMP DOMIN0
RET0:   LDI R1, 0x05        ; +5
        LDI R2, 0xFB        ; -5     -> min FB
        JMP DOMIN1
RET1:   LDI R1, 0xFE        ; -2
        LDI R2, 0xFF        ; -1     -> min FE
        JMP DOMIN2
RET2:   LDI R1, 0x10
        LDI R2, 0x10        ;        -> min 10 (equal)
        JMP DOMIN3
RET3:   LD  R3, [R0]
        LDI R5, 1
        LD  R4, [R5]
        HLT
DOMIN0: CMP R1, R2
        BVS OVF0
        BMI LESS0
        JMP GE0
OVF0:   BPL LESS0
GE0:    ST  [R7], R2
        JMP DONE0
LESS0:  ST  [R7], R1
DONE0:  ADD R7, R7, R6
        JMP RET0
DOMIN1: CMP R1, R2
        BVS OVF1
        BMI LESS1
        JMP GE1
OVF1:   BPL LESS1
GE1:    ST  [R7], R2
        JMP DONE1
LESS1:  ST  [R7], R1
DONE1:  ADD R7, R7, R6
        JMP RET1
DOMIN2: CMP R1, R2
        BVS OVF2
        BMI LESS2
        JMP GE2
OVF2:   BPL LESS2
GE2:    ST  [R7], R2
        JMP DONE2
LESS2:  ST  [R7], R1
DONE2:  ADD R7, R7, R6
        JMP RET2
DOMIN3: CMP R1, R2
        BVS OVF3
        BMI LESS3
        JMP GE3
OVF3:   BPL LESS3
GE3:    ST  [R7], R2
        JMP DONE3
LESS3:  ST  [R7], R1
DONE3:  ADD R7, R7, R6
        JMP RET3
