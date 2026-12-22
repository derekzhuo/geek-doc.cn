.syntax unified
.cpu cortex-m3
.thumb

.macro FAULT_ENTRY name
.global \name
.type \name, %function
\name:
    mov r0, lr
    tst r0, #4
    beq 1f
    mrs r0, psp
    b 2f
1:
    mrs r0, msp
2:
    mov r1, lr
    mrs r2, xpsr
    b fault_entry_c
.size \name, . - \name
.endm

FAULT_ENTRY HardFault_Handler
FAULT_ENTRY MemManage_Handler
FAULT_ENTRY BusFault_Handler
FAULT_ENTRY UsageFault_Handler
