/*
 * gs008 start: stack, direct-mode M trap vector, then call main().
 * Trap entry saves caller-saved registers plus s0-s2 used by -O2 code.
 */

    .section .text.init
    .globl _start
_start:
    /* stack at the top of the 128 MiB RAM (0x80000000 + 0x8000000) */
    li      sp, 0x87fffff0
    la      t0, trap_entry
    csrw    mtvec, t0
    call    main
1:  wfi
    j       1b

    .align 2
trap_entry:
    addi    sp, sp, -160
    sd      ra, 0(sp)
    sd      t0, 8(sp)
    sd      t1, 16(sp)
    sd      t2, 24(sp)
    sd      t3, 32(sp)
    sd      t4, 40(sp)
    sd      t5, 48(sp)
    sd      t6, 56(sp)
    sd      a0, 64(sp)
    sd      a1, 72(sp)
    sd      a2, 80(sp)
    sd      a3, 88(sp)
    sd      a4, 96(sp)
    sd      a5, 104(sp)
    sd      a6, 112(sp)
    sd      a7, 120(sp)
    sd      s0, 128(sp)
    sd      s1, 136(sp)
    sd      s2, 144(sp)
    call    trap_handler
    ld      s2, 144(sp)
    ld      s1, 136(sp)
    ld      s0, 128(sp)
    ld      a7, 120(sp)
    ld      a6, 112(sp)
    ld      a5, 104(sp)
    ld      a4, 96(sp)
    ld      a3, 88(sp)
    ld      a2, 80(sp)
    ld      a1, 72(sp)
    ld      a0, 64(sp)
    ld      t6, 56(sp)
    ld      t5, 48(sp)
    ld      t4, 40(sp)
    ld      t3, 32(sp)
    ld      t2, 24(sp)
    ld      t1, 16(sp)
    ld      t0, 8(sp)
    ld      ra, 0(sp)
    addi    sp, sp, 160
    mret
