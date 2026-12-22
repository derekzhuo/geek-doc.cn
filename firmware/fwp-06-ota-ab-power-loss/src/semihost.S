.syntax unified
.cpu cortex-m3
.thumb

.section .text.semi_call, "ax", %progbits
.type semi_call, %function
.global semi_call
semi_call:
    bkpt 0xab
    bx lr
.size semi_call, . - semi_call
