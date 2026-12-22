.syntax unified
.cpu cortex-m3
.thumb

.global HardFault_Handler
.global UsageFault_Handler
.type HardFault_Handler, %function
.type UsageFault_Handler, %function

HardFault_Handler:
UsageFault_Handler:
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
    mrs r3, msp
    b fault_entry_c
.size HardFault_Handler, . - HardFault_Handler
.size UsageFault_Handler, . - UsageFault_Handler
