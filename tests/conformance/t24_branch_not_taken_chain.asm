; t24_branch_not_taken_chain.asm -- branch to the very next address
; (taken and not taken look the same in PC terms) and a branch to 0x000
; guarded so it runs exactly once.
        CMP R0, R1          ; 0x000: first pass R1=0 -> Z=1 ; second pass Z=0
        BNE END             ; 0x001
        BEQ NEXT1           ; taken to the next address
NEXT1:  BNE NEXT2           ; not taken, falls to the same place
NEXT2:  LDI R1, 1
        JMP 0x000           ; backward to address zero
END:    LDI R2, 0x42
        HLT
