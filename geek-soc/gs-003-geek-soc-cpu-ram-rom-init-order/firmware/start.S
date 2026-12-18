/*
 * GS-003 bare-metal boot marker.
 *
 * This runs in M mode on the QEMU RV64 functional model.  It does not
 * initialize a stack, touch a UART, or require any device other than RAM.
 */

    .section .text.init,"ax",@progbits
    .globl _start
    .type _start,@function
_start:
    auipc t4, 0              /* t4 = address of this instruction */
    li   t0, 0x80010000     /* RAM marker address */
    li   t1, 0x004b4f3330305347
    sd   t1, 0(t0)           /* marker[0] = boot magic */
    csrr t1, mhartid
    sd   t1, 8(t0)           /* marker[1] = hart ID */
    sd   t4, 16(t0)          /* marker[2] = runtime PC sample */

_done:
    j    _done

    .size _start, . - _start
