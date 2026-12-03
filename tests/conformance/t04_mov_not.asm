; t04_mov_not.asm -- the MOV / NOT pseudo-ops (assembled as OR / XOR)
        LDI R1, 0xA5
        MOV R2, R1          ; OR R2,R1,R1 : R2 = A5, N=1
        LDI R7, 0xFF
        NOT R3, R1, R7      ; XOR R3,R1,R7 : R3 = 5A
        MOV R4, R0          ; R0 = 0 -> Z=1
        NOT R5, R7, R7      ; FF^FF = 00 -> Z=1
        MOV R1, R1          ; self move
        HLT
