; t01_nop.asm -- fetch, PC increment and the trace itself (bring-up test)
; Expect: 5 lines, no register/memory writes, flags 0000, ends at HLT.
        NOP
        NOP
        NOP
        NOP
        HLT
