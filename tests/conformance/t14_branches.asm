; t14_branches.asm -- all eight conditions, each taken AND not taken.
; R7 counts passed checks; FAIL writes 0xEE to the LEDs. Expect LEDs = 0x10.
        LDI R1, 1
        LDI R2, 2
        LDI R3, 0x80
        LDI R7, 0
; --- BEQ / BNE ---
        CMP R1, R1          ; Z=1
        BNE FAIL            ; not taken
        BEQ T1              ; taken
        JMP FAIL
T1:     ADD R7, R7, R1
        ADD R7, R7, R1
        CMP R1, R2          ; Z=0
        BEQ FAIL            ; not taken
        BNE T2              ; taken
        JMP FAIL
T2:     ADD R7, R7, R1
        ADD R7, R7, R1
; --- BCS / BCC ---  (after CMP a,b : C=1 iff a >= b unsigned)
        CMP R2, R1          ; 2 >= 1 : C=1
        BCC FAIL
        BCS T3
        JMP FAIL
T3:     ADD R7, R7, R1
        ADD R7, R7, R1
        CMP R1, R2          ; 1 < 2 : C=0
        BCS FAIL
        BCC T4
        JMP FAIL
T4:     ADD R7, R7, R1
        ADD R7, R7, R1
; --- BMI / BPL ---
        CMP R1, R2          ; 1-2 = FF : N=1
        BPL FAIL
        BMI T5
        JMP FAIL
T5:     ADD R7, R7, R1
        ADD R7, R7, R1
        CMP R2, R1          ; 2-1 = 01 : N=0
        BMI FAIL
        BPL T6
        JMP FAIL
T6:     ADD R7, R7, R1
        ADD R7, R7, R1
; --- BVS / BVC ---
        CMP R3, R1          ; 80-01 = 7F : V=1
        BVC FAIL
        BVS T7
        JMP FAIL
T7:     ADD R7, R7, R1
        ADD R7, R7, R1
        CMP R2, R1          ; V=0
        BVS FAIL
        BVC T8
        JMP FAIL
T8:     ADD R7, R7, R1
        ADD R7, R7, R1
        OUT 0x02, R7        ; 0x10 = pass
        HLT
FAIL:   LDI R6, 0xEE
        OUT 0x02, R6
        HLT
