; t18_slow_echo.asm -- the io_ready handshake (SLOW_ECHO, 0-7 stall cycles)
; Every OUT/IN to 0x40 may stall; the trace must be identical to a
; zero-wait machine and nothing may commit while waiting. LEDs = 01 pass.
        LDI R1, 0x5A
        OUT 0x40, R1
        IN  R2, 0x40        ; 5A
        CMP R2, R1
        BNE FAIL
        LDI R1, 0xA5
        OUT 0x40, R1
        IN  R3, 0x40        ; A5
        IN  R4, 0x40        ; A5 again (reads do not change it)
        LDI R5, 1
        LDI R6, 0
LOOP:   OUT 0x40, R6        ; 8 more round trips, values 0..7
        IN  R7, 0x40
        CMP R7, R6
        BNE FAIL
        ADD R6, R6, R5
        LDI R7, 8
        CMP R6, R7
        BNE LOOP
        LDI R7, 0x01
        OUT 0x02, R7
        HLT
FAIL:   LDI R7, 0xEE
        OUT 0x02, R7
        HLT
