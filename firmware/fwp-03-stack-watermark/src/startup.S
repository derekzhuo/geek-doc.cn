.syntax unified
.cpu cortex-m3
.thumb

.section .vectors, "a", %progbits
.align 2
.global vector_table
vector_table:
    .word _stack_end
    .word Reset_Handler
    .word Default_Handler
    .word HardFault_Handler
    .word Default_Handler
    .word Default_Handler
    .word Default_Handler
    .word Default_Handler
    .word Default_Handler
    .word Default_Handler
    .word Default_Handler
    .word Default_Handler
    .word Default_Handler
    .word Default_Handler
    .word Default_Handler
    .word Default_Handler

.section .text.Reset_Handler, "ax", %progbits
.thumb_func
.global Reset_Handler
.type Reset_Handler, %function
Reset_Handler:
    ldr r0, =_stack_start
    ldr r1, =_stack_end
    ldr r2, =0xA5A5A5A5
fill_stack:
    cmp r0, r1
    bhs stack_filled
    str r2, [r0]
    adds r0, r0, #4
    b fill_stack
stack_filled:
    ldr r0, =_sdata
    ldr r1, =_edata
    ldr r2, =_sidata
copy_data:
    cmp r0, r1
    bcs data_copied
    ldr r3, [r2], #4
    str r3, [r0], #4
    b copy_data
data_copied:
    ldr r0, =_sbss
    ldr r1, =_ebss
    movs r2, #0
clear_bss:
    cmp r0, r1
    bcs bss_cleared
    str r2, [r0], #4
    b clear_bss
bss_cleared:
    bl main
main_returned:
    b main_returned
.size Reset_Handler, . - Reset_Handler

.section .text.Default_Handler, "ax", %progbits
.thumb_func
.global Default_Handler
Default_Handler:
    b Default_Handler
.size Default_Handler, . - Default_Handler
