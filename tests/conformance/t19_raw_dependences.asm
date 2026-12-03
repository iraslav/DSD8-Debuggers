; t19_raw_dependences.asm -- back-to-back data dependences (RAW).
; Trivially safe on the multi-cycle baseline; these are exactly the
; sequences a pipelined design must forward or stall on.
        LDI R1, 0x11
        ADD R2, R1, R1      ; uses R1 written by the previous instruction
        ADD R3, R2, R1      ; uses R2 from previous
        SUB R3, R3, R2      ; rd = rs1 from previous
        LDI R4, 0x20
        ST  [R4], R3        ; ST data written just before
        LD  R5, [R4]        ; LD right after ST, same address
        ADD R6, R5, R5      ; load-use
        ST  [R6], R6        ; address and data both just written
        LD  R7, [R6]
        CMP R7, R6          ; flags from CMP ...
        BEQ OK1             ; ... used by the very next branch
        LDI R0, 0xEE
OK1:    ADD R0, R7, R1      ; ALU right after a taken branch
        SHL R0, R0          ; chain through one register
        SHR R0, R0
        SHL R0, R0
        IN  R1, 0x00        ; IN result ...
        ADD R1, R1, R0      ; ... used next
        OUT 0x40, R1        ; OUT of a just-written register
        IN  R2, 0x40
        CMP R2, R1
        BNE BAD
        SUB R3, R2, R1      ; Z=1
        BEQ OK2
BAD:    LDI R0, 0xEE
OK2:    HLT
