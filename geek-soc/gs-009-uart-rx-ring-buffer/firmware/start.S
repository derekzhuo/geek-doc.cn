/*
 * gs009 start: stack, direct-mode M trap vector, full trap frame, sentinel probe.
 *
 * Trap frame (192 bytes, sp-relative after prologue):
 *   0 ra, 8 gp, 16..64 t0..t6, 72..128 a0..a7, 136..160 s0..s3,
 *   168 mepc, 176 mcause, 184 mstatus.
 *
 * All caller-saved GPRs (ra, t0-t6, a0-a7, gp) plus callee-saved s0-s3 used
 * by -O2 code are saved; mepc/mcause/mstatus are also snapshotted so the C
 * handler can verify trap context and restore mepc explicitly before mret.
 * Interrupt traps do NOT increment mepc (unlike synchronous exceptions):
 * hardware already points mepc at the instruction to resume.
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
    addi    sp, sp, -192
    sd      ra, 0(sp)
    sd      gp, 8(sp)
    sd      t0, 16(sp)
    sd      t1, 24(sp)
    sd      t2, 32(sp)
    sd      t3, 40(sp)
    sd      t4, 48(sp)
    sd      t5, 56(sp)
    sd      t6, 64(sp)
    sd      a0, 72(sp)
    sd      a1, 80(sp)
    sd      a2, 88(sp)
    sd      a3, 96(sp)
    sd      a4, 104(sp)
    sd      a5, 112(sp)
    sd      a6, 120(sp)
    sd      a7, 128(sp)
    sd      s0, 136(sp)
    sd      s1, 144(sp)
    sd      s2, 152(sp)
    sd      s3, 160(sp)
    csrr    t0, mepc
    sd      t0, 168(sp)
    csrr    t1, mcause
    sd      t1, 176(sp)
    csrr    t2, mstatus
    sd      t2, 184(sp)

    mv      a0, sp                  /* trap_handler(frame) */
    call    trap_handler

    ld      t0, 168(sp)
    csrw    mepc, t0                /* explicit restore; interrupt mepc unchanged */
    ld      s3, 160(sp)
    ld      s2, 152(sp)
    ld      s1, 144(sp)
    ld      s0, 136(sp)
    ld      a7, 128(sp)
    ld      a6, 120(sp)
    ld      a5, 112(sp)
    ld      a4, 104(sp)
    ld      a3, 96(sp)
    ld      a2, 88(sp)
    ld      a1, 80(sp)
    ld      a0, 72(sp)
    ld      t6, 64(sp)
    ld      t5, 56(sp)
    ld      t4, 48(sp)
    ld      t3, 40(sp)
    ld      t2, 32(sp)
    ld      t1, 24(sp)
    ld      t0, 16(sp)
    ld      gp, 8(sp)
    ld      ra, 0(sp)
    addi    sp, sp, 192
    mret

/*
 * gs009_sentinel_probe(): load distinct 64-bit sentinels into every register
 * the trap frame saves (except s3, the comparison scratch), execute a pure
 * nop window where real UART RX interrupts can land, then verify every
 * register was restored bit-for-bit. Returns 0 on pass, 1 on any mismatch.
 */
    .globl gs009_sentinel_probe
gs009_sentinel_probe:
    addi    sp, sp, -40
    sd      gp, 0(sp)
    sd      s0, 8(sp)
    sd      s1, 16(sp)
    sd      s2, 24(sp)
    sd      s3, 32(sp)

    li      gp, 0x1357246813572468
    li      t0, 0x2468135790246813
    li      t1, 0x55aa55aa55aa55aa
    li      t2, 0x1234876512348765
    li      t3, 0xabcdef0123456789
    li      t4, 0x0f1e2d3c4b5a6978
    li      t5, 0x8877665544332211
    li      t6, 0x99aabbccddeeff00
    li      a0, 0x1122334455667788
    li      a1, 0x3333444455556666
    li      a2, 0x777788889999aaaa
    li      a3, 0xdeadbeefcafebabe
    li      a4, 0x0102030405060708
    li      a5, 0xfedcba9876543210
    li      a6, 0x13579bdf2468ace0
    li      a7, 0x0badc0de0badc0de
    li      s0, 0x1111111122222222
    li      s1, 0x3333333344444444
    li      s2, 0x5555555566666666

    .rept 60000
    nop
    .endr

    li      s3, 0x1357246813572468
    bne     gp, s3, probe_fail
    li      s3, 0x2468135790246813
    bne     t0, s3, probe_fail
    li      s3, 0x55aa55aa55aa55aa
    bne     t1, s3, probe_fail
    li      s3, 0x1234876512348765
    bne     t2, s3, probe_fail
    li      s3, 0xabcdef0123456789
    bne     t3, s3, probe_fail
    li      s3, 0x0f1e2d3c4b5a6978
    bne     t4, s3, probe_fail
    li      s3, 0x8877665544332211
    bne     t5, s3, probe_fail
    li      s3, 0x99aabbccddeeff00
    bne     t6, s3, probe_fail
    li      s3, 0x3333444455556666
    bne     a1, s3, probe_fail
    li      s3, 0x777788889999aaaa
    bne     a2, s3, probe_fail
    li      s3, 0xdeadbeefcafebabe
    bne     a3, s3, probe_fail
    li      s3, 0x0102030405060708
    bne     a4, s3, probe_fail
    li      s3, 0xfedcba9876543210
    bne     a5, s3, probe_fail
    li      s3, 0x13579bdf2468ace0
    bne     a6, s3, probe_fail
    li      s3, 0x0badc0de0badc0de
    bne     a7, s3, probe_fail
    li      s3, 0x1111111122222222
    bne     s0, s3, probe_fail
    li      s3, 0x3333333344444444
    bne     s1, s3, probe_fail
    li      s3, 0x5555555566666666
    bne     s2, s3, probe_fail
    /* a0 checked last, then reused as return value */
    li      s3, 0x1122334455667788
    bne     a0, s3, probe_fail
    li      a0, 0
    j       probe_done
probe_fail:
    li      a0, 1
probe_done:
    ld      s3, 32(sp)
    ld      s2, 24(sp)
    ld      s1, 16(sp)
    ld      s0, 8(sp)
    ld      gp, 0(sp)
    addi    sp, sp, 40
    ret
