.syntax unified
.cpu cortex-m3
.thumb

.equ UART0_DR,   0x4000C000
.equ UART0_FR,   0x4000C018
.equ UART_TXFF,  (1 << 5)

.section .vectors, "a", %progbits
.align 2
.global vector_table
.type vector_table, %object
vector_table:
#ifdef BAD_SP
    .word 0x20000000
#else
    .word _estack
#endif
#if defined(BAD_RESET_EVEN)
    .word 0x00000040
#elif defined(BAD_RESET_WRONG)
    .word Default_Handler
#else
    .word Reset_Handler
#endif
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
.size vector_table, . - vector_table

.section .text.Reset_Handler, "ax", %progbits
.thumb_func
.global Reset_Handler
.type Reset_Handler, %function
Reset_Handler:
#ifdef PREFILL_RAM
    ldr r0, =_sdata
    ldr r1, =_ebss
    ldr r2, =0xBAD0BAD0
prefill_ram:
    cmp r0, r1
    bhs prefill_done
    str r2, [r0], #4
    b prefill_ram
prefill_done:
#endif

#ifndef SKIP_DATA_COPY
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
#endif

#ifndef SKIP_BSS_CLEAR
    ldr r0, =_sbss
    ldr r1, =_ebss
    movs r2, #0
clear_bss:
    cmp r0, r1
    bcs bss_cleared
    str r2, [r0], #4
    b clear_bss
bss_cleared:
#endif

    bl main
main_returned:
    b main_returned
.size Reset_Handler, . - Reset_Handler

.section .text.uart_puts_asm, "ax", %progbits
.thumb_func
uart_puts_asm:
    ldr r3, =UART0_DR
    ldr r2, =UART0_FR
    movs r1, #UART_TXFF
uart_wait:
    ldr r4, [r2]
    tst r4, r1
    bne uart_wait
    ldrb r4, [r0]
    cbz r4, uart_done
    str r4, [r3]
    adds r0, r0, #1
    b uart_wait
uart_done:
    bx lr
.size uart_puts_asm, . - uart_puts_asm

.section .text.HardFault_Handler, "ax", %progbits
.thumb_func
.global HardFault_Handler
.type HardFault_Handler, %function
HardFault_Handler:
    ldr r0, =msg_hardfault
    bl uart_puts_asm
hardfault_loop:
    b hardfault_loop
.size HardFault_Handler, . - HardFault_Handler

.section .text.Default_Handler, "ax", %progbits
.thumb_func
.global Default_Handler
.type Default_Handler, %function
Default_Handler:
    ldr r0, =msg_default
    bl uart_puts_asm
default_loop:
    b default_loop
.size Default_Handler, . - Default_Handler

.section .rodata
msg_hardfault:
    .asciz "HARDFAULT\n"
msg_default:
    .asciz "DEFAULT_HANDLER\n"
