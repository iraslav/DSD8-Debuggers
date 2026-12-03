; t17_io_ports.asm -- every standard port; reads of unmapped / write-only
; ports return 0x00; IN never touches flags. (harness: switches = buttons
; = 0, UART has no byte waiting, timer left disabled.)
        LDI R1, 0x80
        ADD R1, R1, R1      ; flags 1011
        IN  R2, 0x00        ; SWITCHES    -> 00
        IN  R3, 0x01        ; BUTTONS     -> 00
        LDI R4, 0x5B
        OUT 0x02, R4        ; LEDS        <- 5B
        IN  R5, 0x02        ; LEDS read   -> 00
        OUT 0x10, R4        ; SEG_VALUE
        LDI R4, 0x03
        OUT 0x11, R4        ; SEG_ENABLE
        IN  R5, 0x10        ; -> 00
        OUT 0x20, R4        ; UART_TX (accepted immediately)
        IN  R6, 0x21        ; UART_RX -> 00
        IN  R6, 0x22        ; UART_STATUS -> 00
        LDI R4, 0x02
        OUT 0x31, R4        ; TIMER_CTRL: clear, stay disabled
        IN  R6, 0x30        ; TIMER_COUNT -> 00
        IN  R7, 0x41        ; unmapped (extension space) -> 00
        IN  R7, 0xFF        ; unmapped -> 00
        OUT 0xFF, R4        ; unmapped write discarded, no stall
        OUT 0x03, R4        ; reserved local gap, discarded
        HLT
