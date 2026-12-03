; t13_jmp.asm -- JMP forward, backward and to the next address
        LDI R1, 1
        JMP FWD
        LDI R7, 0xEE        ; skipped
        LDI R7, 0xEE        ; skipped
FWD:    LDI R2, 2
        JMP BACK
MID:    LDI R3, 3
        JMP NEXT
NEXT:   JMP END
BACK:   LDI R4, 4
        JMP MID
END:    LDI R5, 5
        HLT
