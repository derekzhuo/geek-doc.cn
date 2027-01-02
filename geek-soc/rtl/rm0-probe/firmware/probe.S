/* RM0 probe: one bare-metal image that walks the RV64IMAC + M/S + Sv39 support
 * matrix and reports one PASS/FAIL line per test id, then exits via the SiFive
 * Test Finisher with code 66 (or 1/2 on failure).
 *
 * The same binary is the shared entry for the golden targets:
 *   qemu-system-riscv64 -M virt        (stock QEMU: UART + finisher + CLINT)
 *   qemu-system-riscv64 -M geek_soc64  (custom machine: finisher + UART at
 *      0x101000, no CLINT/ACLINT; the probe picks the UART from two
 *      candidate bases and skips the mtime tests when mtimecmp never
 *      asserts MTIP)
 *   RTL simulator (RM1+): same signature words at 0x80010000
 *
 * Trap-resume convention: the M-mode handler advances mepc by 2 when mepc[1]
 * is set, else by 4 (C-extension convention). All deliberately faulting
 * compressed instructions in this probe are placed at PC ≡ 2 mod 4 so the
 * convention is exact for QEMU TCG (which stores the PC verbatim in mepc) and
 * for RTL cores that flag compressed mepc.
 *
 * Signature block (0x80010000, qtest-readable):
 *   +0  magic 0x524D305350524F42 ("RM0SPROB")
 *   +8  tests   +16 passes   +24 fails   +32 done flag ("DONE"/0xDEADBEEF)
 *   +40 per test: [id][pass][got][exp], 32 bytes each
 */
    .section .text.init
    .globl _start
    .p2align 2
_start:
    /* Trap vectors before anything else can fault. */
    la      t0, m_trap
    csrw    mtvec, t0
    la      t0, s_trap
    csrw    stvec, t0
    li      sp, 0x80080000
    csrw    medeleg, zero
    csrw    mideleg, zero
    csrw    mie, zero
    csrci   mstatus, 0x8          /* MIE off */
    csrw    mscratch, zero

    li      t1, 0x80010000
    li      t2, 0x524D305350524F42    /* "RM0SPROB" */
    sd      t2, 0(t1)
    sd      zero, 8(t1)               /* tests  */
    sd      zero, 16(t1)              /* passes */
    sd      zero, 24(t1)              /* fails  */
    sd      zero, 32(t1)              /* done   */
    la      t0, sig_cursor
    li      t1, 0x80010040
    sd      t1, 0(t0)

    /* UART detection: probe candidate bases; a load access fault or a LSR
     * without TX/RX ready bits means "not a UART here". Candidates:
     * 0x10000000 (QEMU virt 16550) and 0x101000 (geek_soc64 window slot).
     * norvc + 4-byte alignment: any fault here must resume with mepc+4
     * (the compressed heuristic only works on real compressed instrs). */
    .p2align 2
    .option push
    .option norvc
    la      t6, uart_cand
    la      t1, uart_base
    sd      zero, 0(t1)
1:  ld      t3, 0(t6)
    beqz    t3, 5f
    la      t1, expect_cause
    li      t2, 5
    sd      t2, 0(t1)
    la      t1, trap_seen
    sd      zero, 0(t1)
    lbu     t2, 5(t3)
    la      t1, trap_seen
    ld      t4, 0(t1)
    bnez    t4, 4f                 /* trapped => no UART at this address */
    andi    t2, t2, 0x60
    beqz    t2, 4f
    la      t1, uart_base
    sd      t3, 0(t1)
    j       5f
4:  addi    t6, t6, 8
    j       1b
5:  la      t1, expect_cause
    sd      zero, 0(t1)

    /* CLINT/ACLINT detection: geek_soc64 does not fault on loads from
     * unassigned addresses (they read 0), so load probing cannot tell the
     * machines apart. Instead arm mtimecmp a short way ahead and poll
     * mip.MTIP: a real CLINT asserts MTIP within ~100 ticks, while
     * geek_soc64 (no ACLINT) faults the mtimecmp store (cause 7) - the
     * store itself is the absence signal. On timeout or store fault the
     * interrupt tests (T170/171) and mtimecmp acks are skipped instead
     * of hanging. */
    la      t1, clint_flag
    sd      zero, 0(t1)
    la      t1, expect_cause
    li      t2, 5
    sd      t2, 0(t1)
    la      t1, trap_seen
    sd      zero, 0(t1)
    li      t2, 0x200BFF8
    ld      t1, 0(t2)              /* mtime (dead bus reads 0 on geek_soc64) */
    addi    t1, t1, 100
    la      t5, expect_cause
    li      t4, 7                  /* geek_soc64: MMIO store => access fault */
    sd      t4, 0(t5)
    la      t5, trap_seen
    sd      zero, 0(t5)
    li      t2, 0x2004000
    sd      t1, 0(t2)              /* mtimecmp = mtime + 100 */
    la      t5, trap_seen
    ld      t4, 0(t5)
    bnez    t4, 6f                 /* store trapped => no CLINT (geek_soc64) */
    li      t3, 200000             /* poll budget */
1:  csrr    t4, mip
    srli    t4, t4, 7
    andi    t4, t4, 1
    bnez    t4, 2f                 /* MTIP set => CLINT present */
    addi    t3, t3, -1
    bnez    t3, 1b
    j       6f                     /* timeout => no CLINT */
2:  la      t1, clint_flag
    li      t2, 1
    sd      t2, 0(t1)
    li      t2, 0x2004000
    li      t1, -1
    sd      t1, 0(t2)              /* disarm: mtimecmp = max */
6:  la      t1, expect_cause
    sd      zero, 0(t1)
    .option pop

    la      a0, str_banner
    call    puts

/* ---- test scaffolding ----------------------------------------------------- */
    .macro T_BEGIN id
    la      s1, fails
    ld      s1, 0(s1)
    li      s0, \id
    .endm
    .macro CHK reg, val
    li      t4, \val
    beq     \reg, t4, 98f
    la      t5, fails
    ld      t6, 0(t5)
    addi    t6, t6, 1
    sd      t6, 0(t5)
    la      t5, chk_got
    sd      \reg, 0(t5)
    la      t5, chk_exp
    sd      t4, 0(t5)
98:
    .endm
    .macro CHKNE reg, val
    li      t4, \val
    bne     \reg, t4, 98f
    la      t5, fails
    ld      t6, 0(t5)
    addi    t6, t6, 1
    sd      t6, 0(t5)
    la      t5, chk_got
    sd      \reg, 0(t5)
    la      t5, chk_exp
    sd      t4, 0(t5)
98:
    .endm
    .macro T_END
    la      s2, fails
    ld      s2, 0(s2)
    li      s3, 1
    beq     s1, s2, 4f
    li      s3, 0
4:  call    record
    .endm

/* ---- RV64I base ----------------------------------------------------------- */
    T_BEGIN 1
    lui     t0, 0x12345
    CHK     t0, 0x12345000
    T_END
    T_BEGIN 2
2:  auipc   t0, 0
    la      t2, 2b
    sub     t0, t0, t2
    CHK     t0, 0
    T_END
    T_BEGIN 3
    li      t0, 5
    addi    t0, t0, -1
    CHK     t0, 4
    T_END
    T_BEGIN 4
    li      t0, -1
    slti    t0, t0, 0
    CHK     t0, 1
    T_END
    T_BEGIN 5
    li      t0, -1
    sltiu   t0, t0, 1
    CHK     t0, 0
    T_END
    T_BEGIN 6
    li      t0, 0xFF
    andi    t0, t0, 0x0F
    CHK     t0, 0x0F
    T_END
    T_BEGIN 7
    li      t0, 0xF0
    ori     t0, t0, 0x0F
    CHK     t0, 0xFF
    T_END
    T_BEGIN 8
    li      t0, 0xFF
    xori    t0, t0, 0x0F
    CHK     t0, 0xF0
    T_END
    T_BEGIN 9
    li      t0, 1
    slli    t0, t0, 40
    CHK     t0, 0x10000000000
    T_END
    T_BEGIN 10
    li      t0, 0x8000000000000000
    srli    t0, t0, 63
    CHK     t0, 1
    T_END
    T_BEGIN 11
    li      t0, -8
    srai    t0, t0, 3
    CHK     t0, -1
    T_END
    T_BEGIN 12
    li      t0, 0x100000005
    addiw   t0, t0, 0
    CHK     t0, 5
    T_END
    T_BEGIN 13
    li      t0, 1
    slliw   t0, t0, 31
    CHK     t0, -2147483648
    T_END
    T_BEGIN 14
    li      t0, 0xFFFFFFFF80000000
    srliw   t0, t0, 31
    CHK     t0, 1
    T_END
    T_BEGIN 15
    li      t0, 0xFFFFFFFF80000000
    sraiw   t0, t0, 31
    CHK     t0, -1
    T_END
    T_BEGIN 16
    li      t0, 7
    li      t2, 5
    add     t0, t0, t2
    CHK     t0, 12
    T_END
    T_BEGIN 17
    li      t0, 7
    li      t2, 5
    sub     t0, t0, t2
    CHK     t0, 2
    T_END
    T_BEGIN 18
    li      t0, 1
    li      t2, 7
    sll     t0, t0, t2
    CHK     t0, 128
    T_END
    T_BEGIN 19
    li      t0, -1
    li      t2, 1
    slt     t0, t0, t2
    CHK     t0, 1
    T_END
    T_BEGIN 20
    li      t0, -1
    li      t2, 1
    sltu    t0, t0, t2
    CHK     t0, 0
    T_END
    T_BEGIN 21
    li      t0, 0xF0
    li      t2, 0x0F
    xor     t0, t0, t2
    CHK     t0, 0xFF
    T_END
    T_BEGIN 22
    li      t0, 0x8000000000000000
    li      t2, 60
    srl     t0, t0, t2
    CHK     t0, 8
    T_END
    T_BEGIN 23
    li      t0, -16
    li      t2, 2
    sra     t0, t0, t2
    CHK     t0, -4
    T_END
    T_BEGIN 24
    li      t0, 0xF0
    li      t2, 0x0F
    or      t0, t0, t2
    CHK     t0, 0xFF
    T_END
    T_BEGIN 25
    li      t0, 0xFF
    li      t2, 0x0F
    and     t0, t0, t2
    CHK     t0, 0x0F
    T_END
    T_BEGIN 26
    li      t0, -1
    li      t2, 1
    addw    t0, t0, t2
    CHK     t0, 0
    T_END
    T_BEGIN 27
    li      t0, 0
    li      t2, 1
    subw    t0, t0, t2
    CHK     t0, -1
    T_END
    T_BEGIN 28
    li      t0, 1
    li      t2, 31
    sllw    t0, t0, t2
    CHK     t0, -2147483648
    T_END
    T_BEGIN 29
    li      t0, 0xFFFFFFFF80000000
    li      t2, 31
    srlw    t0, t0, t2
    CHK     t0, 1
    T_END
    T_BEGIN 30
    li      t0, 0xFFFFFFFF80000000
    li      t2, 31
    sraw    t0, t0, t2
    CHK     t0, -1
    T_END

    .macro BTEST id, ins, v1, v2, exp
    T_BEGIN \id
    li      t0, \v1
    li      t2, \v2
    li      t3, 0
    \ins    t0, t2, 97f
    j       96f
97: li      t3, 1
96: CHK     t3, \exp
    T_END
    .endm
    BTEST   31, beq,  5, 5, 1
    BTEST   32, beq,  5, 6, 0
    BTEST   33, bne,  5, 6, 1
    BTEST   34, blt, -1, 1, 1
    BTEST   35, bge,  1, 1, 1
    BTEST   36, bltu, -1, 1, 0
    BTEST   37, bgeu, -1, 1, 1

    T_BEGIN 38
    la      t3, 96f
    jal     t1, jal_target
96: j       fail_halt              /* not reached: jal must divert */
jal_target:
    sub     t1, t1, t3             /* rd must equal PC+4 of jal == label 96 */
    CHK     t1, 0
    T_END
    T_BEGIN 39
    la      t0, jalr_target
    la      t3, 96f
    jalr    t1, 0(t0)
96: j       fail_halt              /* not reached: jalr must divert */
jalr_target:
    sub     t1, t1, t3
    CHK     t1, 0
    T_END
    T_BEGIN 40
    fence
    li      t0, 0x55
    CHK     t0, 0x55
    T_END
    /* fence.i: patch a fresh "addi a0,a0,1; ret" stub, then execute it */
    T_BEGIN 41
    li      a0, 0
    la      t0, jit
    li      t1, 0x00150513
    sw      t1, 0(t0)
    li      t1, 0x00008067
    sw      t1, 4(t0)
    fence.i
    jalr    ra, 0(t0)
    CHK     a0, 1
    T_END

    /* Little-endian: with dat = 0x8000000000000000, byte 7 = 0x80,
     * halfword at 6 = 0x8000, word at 4 = 0x80000000. */
    .macro LDTEST id, ldop, off, exp
    T_BEGIN \id
    la      t2, dat
    li      t0, 0x8000000000000000
    sd      t0, 0(t2)
    \ldop   t1, \off(t2)
    CHK     t1, \exp
    T_END
    .endm
    LDTEST  42, lb,  7, 0xFFFFFFFFFFFFFF80
    LDTEST  43, lbu, 7, 0x0000000000000080
    LDTEST  44, lh,  6, 0xFFFFFFFFFFFF8000
    LDTEST  45, lhu, 6, 0x0000000000008000
    LDTEST  46, lw,  4, 0xFFFFFFFF80000000
    LDTEST  47, lwu, 4, 0x0000000080000000
    LDTEST  48, ld,  0, 0x8000000000000000
    LDTEST  49, ld,  0, 0x8000000000000000

    .macro STTEST id, stop, val, exp
    T_BEGIN \id
    la      t2, dat
    sd      zero, 0(t2)
    li      t0, \val
    \stop   t0, 0(t2)
    ld      t1, 0(t2)
    CHK     t1, \exp
    T_END
    .endm
    STTEST  50, sb, 0x5A, 0x5A
    STTEST  51, sh, 0xBEEF, 0xBEEF
    STTEST  52, sw, 0xDEADBEEF, 0xDEADBEEF
    STTEST  53, sd, 0x1122334455667788, 0x1122334455667788

/* ---- traps: ecall / ebreak / illegal -------------------------------------- */
    T_BEGIN 54
    la      t1, expect_cause
    li      t2, 11
    sd      t2, 0(t1)
    la      t1, trap_seen
    sd      zero, 0(t1)
    ecall
    la      t1, trap_seen
    ld      t0, 0(t1)
    CHK     t0, 1
    T_END
    T_BEGIN 55
    la      t1, expect_cause
    li      t2, 3
    sd      t2, 0(t1)
    la      t1, trap_seen
    sd      zero, 0(t1)
    .option push
    .option norvc
    ebreak                         /* 4-byte ebreak: handler steps 4 */
    .option pop
    la      t1, trap_seen
    ld      t0, 0(t1)
    CHK     t0, 1
    T_END
    T_BEGIN 56
    la      t1, expect_cause
    li      t2, 2
    sd      t2, 0(t1)
    la      t1, trap_seen
    sd      zero, 0(t1)
    .p2align 2
ill32:
    .word   0x0000000b             /* custom-0: illegal without the extension */
    la      t1, trap_seen
    ld      t0, 0(t1)
    CHK     t0, 1
    la      t1, trap_mepc
    ld      t2, 0(t1)
    la      t1, ill32
    sub     t2, t2, t1
    CHK     t2, 0                  /* mepc = faulting PC exactly */
    T_END
    /* Illegal compressed instruction at a PC congruent to 2 mod 4: mepc holds
     * the faulting PC itself (bit 1 is set by the address, QEMU TCG does not
     * flag it separately) and the handler resumes with a 2-byte step. */
    T_BEGIN 57
    la      t1, expect_cause
    li      t2, 2
    sd      t2, 0(t1)
    la      t1, trap_seen
    sd      zero, 0(t1)
    .p2align 2
    c.nop                          /* land the halfword at PC[1] = 1 */
illc:
    .half   0x0000
    la      t1, trap_seen
    ld      t0, 0(t1)
    CHK     t0, 1
    la      t1, trap_mepc
    ld      t2, 0(t1)
    la      t1, illc
    sub     t2, t2, t1
    CHK     t2, 0                  /* mepc = faulting PC exactly */
    T_END
    T_BEGIN 58
    la      t1, expect_cause
    li      t2, 3
    sd      t2, 0(t1)
    la      t1, trap_seen
    sd      zero, 0(t1)
    .p2align 2
    c.nop                          /* c.ebreak at PC[1] = 1: resume +2 */
    c.ebreak                       /* 2-byte breakpoint */
    la      t1, trap_seen
    ld      t0, 0(t1)
    CHK     t0, 1
    T_END

/* ---- Zicsr ---------------------------------------------------------------- */
    T_BEGIN 60
    csrr    t0, mhartid
    CHK     t0, 0
    T_END
    T_BEGIN 61
    li      t0, 0x1234
    csrw    mscratch, t0
    csrr    t1, mscratch
    CHK     t1, 0x1234
    T_END
    T_BEGIN 62
    li      t0, 0x00F0
    csrs    mscratch, t0
    csrr    t1, mscratch
    CHK     t1, 0x12F4
    T_END
    T_BEGIN 63
    li      t0, 0x0F00
    csrc    mscratch, t0
    csrr    t1, mscratch
    CHK     t1, 0x10F4
    T_END
    T_BEGIN 64
    csrrwi  t1, mscratch, 0x1F
    csrr    t2, mscratch
    CHK     t2, 0x1F
    T_END
    T_BEGIN 65
    csrrwi  t1, mscratch, 0x0      /* clear, then set bit 4 */
    csrrsi  t1, mscratch, 0x10
    csrr    t2, mscratch
    CHK     t2, 0x10
    T_END
    T_BEGIN 66
    csrrci  t1, mscratch, 0x10     /* clear bit 4 again */
    csrr    t2, mscratch
    CHK     t2, 0x0
    T_END
    T_BEGIN 67
    csrr    t0, misa
    li      t1, (1 << 0) | (1 << 2) | (1 << 8) | (1 << 12) | (1 << 18)
    and     t0, t0, t1
    sub     t0, t0, t1
    CHK     t0, 0                  /* A C I M S all advertised */
    T_END

/* ---- M extension ----------------------------------------------------------- */
    T_BEGIN 80
    li      t0, -7
    li      t2, 3
    mul     t0, t0, t2
    CHK     t0, -21
    T_END
    T_BEGIN 81
    li      t0, -7
    li      t2, 3
    mulh    t0, t0, t2
    CHK     t0, -1
    T_END
    T_BEGIN 82
    li      t0, -7
    li      t2, 3
    mulhsu  t0, t0, t2
    CHK     t0, -1
    T_END
    T_BEGIN 83
    li      t0, -7
    li      t2, 3
    mulhu   t0, t0, t2
    CHK     t0, 2                  /* (2^64-7)*3 >> 64 = 2 */
    T_END
    T_BEGIN 84
    li      t0, 20
    li      t2, 3
    div     t0, t0, t2
    CHK     t0, 6
    T_END
    T_BEGIN 85
    li      t0, -20
    li      t2, 3
    div     t0, t0, t2
    CHK     t0, -6
    T_END
    T_BEGIN 86
    li      t0, 1
    li      t2, 0
    div     t0, t0, t2
    CHK     t0, -1
    T_END
    T_BEGIN 87
    li      t0, 20
    li      t2, 3
    divu    t0, t0, t2
    CHK     t0, 6
    T_END
    T_BEGIN 88
    li      t0, 1
    li      t2, 0
    divu    t0, t0, t2
    CHK     t0, -1
    T_END
    T_BEGIN 89
    li      t0, 20
    li      t2, 3
    rem     t0, t0, t2
    CHK     t0, 2
    T_END
    T_BEGIN 90
    li      t0, -20
    li      t2, 3
    rem     t0, t0, t2
    CHK     t0, -2
    T_END
    T_BEGIN 91
    li      t0, 20
    li      t2, 0
    rem     t0, t0, t2
    CHK     t0, 20
    T_END
    T_BEGIN 92
    li      t0, 20
    li      t2, 3
    remu    t0, t0, t2
    CHK     t0, 2
    T_END
    T_BEGIN 93
    li      t0, 0x100000005
    li      t2, 3
    mulw    t0, t0, t2
    CHK     t0, 15
    T_END
    T_BEGIN 94
    li      t0, -20
    li      t2, 3
    divw    t0, t0, t2
    CHK     t0, -6
    T_END
    T_BEGIN 95
    li      t0, 1
    li      t2, 0
    divw    t0, t0, t2
    CHK     t0, -1
    T_END
    T_BEGIN 96
    li      t0, 0x80000000
    li      t2, 1
    divuw   t0, t0, t2
    CHK     t0, 0xFFFFFFFF80000000 /* quotient sign-extended per spec */
    T_END
    T_BEGIN 97
    li      t0, -20
    li      t2, 3
    remw    t0, t0, t2
    CHK     t0, -2
    T_END
    T_BEGIN 98
    li      t0, 20
    li      t2, 0
    remw    t0, t0, t2
    CHK     t0, 20
    T_END
    T_BEGIN 99
    li      t0, 0x80000000
    li      t2, 3
    remuw   t0, t0, t2
    CHK     t0, 2
    T_END

/* ---- A extension ------------------------------------------------------------ */
    .macro AMOTEST id, ins, w, op1, op2, exp
    T_BEGIN \id
    li      t0, \op1
    .if \w
    la      t3, dat
    sw      t0, 0(t3)
    li      t2, \op2
    \ins    t1, t2, (t3)
    lwu     t3, 0(t3)
    .else
    la      t3, dat
    sd      t0, 0(t3)
    li      t2, \op2
    \ins    t1, t2, (t3)
    ld      t3, 0(t3)
    .endif
    CHK     t1, \op1               /* rd = old value */
    CHK     t3, \exp               /* memory = new value */
    T_END
    .endm
    AMOTEST 100, amoswap.w, 1, 0x1234, 0x5678, 0x5678
    AMOTEST 101, amoadd.w,  1, 0x7FFFFFFF, 1, 0x80000000
    AMOTEST 102, amoxor.w,  1, 0xFF00, 0x0FF0, 0xF0F0
    AMOTEST 103, amoand.w,  1, 0xFF00, 0x0FF0, 0x0F00
    AMOTEST 104, amoor.w,   1, 0xFF00, 0x000F, 0xFF0F
    AMOTEST 105, amomin.w,  1, -5, 3, 0x00000000FFFFFFFB
    AMOTEST 106, amomax.w,  1, -5, 3, 0x0000000000000003
    AMOTEST 107, amominu.w, 1, -5, 3, 3
    AMOTEST 108, amomaxu.w, 1, -5, 3, 0x00000000FFFFFFFB
    AMOTEST 109, amoswap.d, 0, 0x1122334455667788, 0x99AABBCCDDEEFF00, 0x99AABBCCDDEEFF00
    AMOTEST 110, amoadd.d,  0, 0x7FFFFFFFFFFFFFFF, 1, 0x8000000000000000
    AMOTEST 111, amoxor.d,  0, 0xFF00, 0x00FF, 0xFFFF
    AMOTEST 112, amoand.d,  0, 0xFF00, 0x0FF0, 0x0F00
    AMOTEST 113, amoor.d,   0, 0xFF00, 0x000F, 0xFF0F
    AMOTEST 114, amomin.d,  0, -5, 3, 0xFFFFFFFFFFFFFFFB
    AMOTEST 115, amomax.d,  0, -5, 3, 3
    AMOTEST 116, amominu.d, 0, -5, 3, 3
    AMOTEST 117, amomaxu.d, 0, -5, 3, 0xFFFFFFFFFFFFFFFB
    T_BEGIN 118
    la      t2, dat
    sd      zero, 0(t2)
    lr.w    t0, (t2)
    li      t1, 0x41
    sc.w    t1, t1, (t2)
    CHK     t0, 0
    CHK     t1, 0                  /* sc succeeds: reservation held */
    lwu     t3, dat
    CHK     t3, 0x41
    T_END
    T_BEGIN 119
    la      t2, dat
    sd      zero, 0(t2)
    lr.d    t0, (t2)
    li      t1, 0x4000000000000000
    sc.d    t1, t1, (t2)
    CHK     t0, 0
    CHK     t1, 0
    ld      t3, dat
    CHK     t3, 0x4000000000000000
    T_END
    T_BEGIN 120                  /* lr/sc loop, same-hart retry */
    la      t2, dat
    sd      zero, 0(t2)
1:  lr.w    t0, (t2)
    addi    t0, t0, 1
    sc.w    t1, t0, (t2)
    bnez    t1, 1b
    lwu     t3, dat
    CHK     t3, 1
    T_END

/* ---- C extension (explicit compressed forms) -------------------------------- */
    T_BEGIN 140
    li      t0, 5
    c.addi  t0, 1
    CHK     t0, 6
    T_END
    T_BEGIN 141
    mv      t3, sp
    addi    sp, sp, -16
    c.addi4spn a2, sp, 8          /* a2 = sp + 8 (pre-decrement value) */
    addi    sp, sp, 16
    addi    t1, t3, -8             /* expected: original sp - 16 + 8 */
    sub     a2, a2, t1
    CHK     a2, 0
    T_END
    T_BEGIN 142
    li      t3, 0x80080000
    mv      sp, t3
    c.addi16sp sp, -16
    c.addi16sp sp, 16
    CHK     sp, 0x80080000
    T_END
    T_BEGIN 143
    c.lui   t0, 0x1
    CHK     t0, 0x1000
    T_END
    T_BEGIN 144
    c.li    t0, -1
    CHK     t0, -1
    T_END
    T_BEGIN 145
    li      t0, 7
    c.mv    t1, t0
    CHK     t1, 7
    T_END
    T_BEGIN 146
    li      t0, 1
    c.slli  t0, 31
    CHK     t0, 0x80000000
    T_END
    T_BEGIN 147
    la      t2, dat
    sd      zero, 0(t2)
    la      a3, dat
    li      a4, 0x1122334455667788
    c.sd    a4, 0(a3)
    c.ld    a2, 0(a3)
    CHK     a2, 0x1122334455667788
    T_END
    T_BEGIN 148
    la      t2, dat
    sw      zero, 0(t2)
    la      a3, dat
    li      a4, 0xDEADBEEF
    c.sw    a4, 0(a3)
    lwu     t1, 0(a3)
    CHK     t1, 0xDEADBEEF
    T_END
    T_BEGIN 149
    addi    sp, sp, -32
    li      t0, 0xCAFEBABEDEADBEEF
    c.sdsp  t0, 24(sp)
    c.ldsp  t1, 24(sp)
    addi    sp, sp, 32
    CHK     t1, 0xCAFEBABEDEADBEEF
    T_END
    T_BEGIN 150
    addi    sp, sp, -32
    li      t0, 0x0BADF00D
    c.swsp  t0, 20(sp)
    lwu     t1, 20(sp)
    addi    sp, sp, 32
    CHK     t1, 0x0BADF00D
    T_END
    T_BEGIN 151
    li      a2, 0xFF
    c.andi  a2, 0x0F
    CHK     a2, 0x0F
    T_END
    T_BEGIN 152
    li      a2, 0x40
    c.srli  a2, 4
    CHK     a2, 4
    T_END
    T_BEGIN 153
    li      a2, -16
    c.srai  a2, 3
    CHK     a2, -2
    T_END
    T_BEGIN 154
    li      a2, 0xF0
    li      a4, 0x0F
    c.and   a2, a4
    CHK     a2, 0
    T_END
    T_BEGIN 155
    li      a2, 0xF0
    li      a4, 0x0F
    c.or    a2, a4
    CHK     a2, 0xFF
    T_END
    T_BEGIN 156
    li      a2, 0xF0
    li      a4, 0x0F
    c.xor   a2, a4
    CHK     a2, 0xFF
    T_END
    T_BEGIN 157
    li      a2, 12
    li      a4, 5
    c.sub   a2, a4
    CHK     a2, 7
    T_END
    T_BEGIN 158
    li      t0, 12
    li      t2, 5
    c.add   t0, t2
    CHK     t0, 17
    T_END
    T_BEGIN 159
    li      t0, 0x100000005
    c.addiw t0, 0
    CHK     t0, 5
    T_END
    T_BEGIN 160
    li      a2, 7
    li      a4, 5
    c.addw  a2, a4
    CHK     a2, 12
    T_END
    T_BEGIN 161
    li      a2, 7
    li      a4, 5
    c.subw  a2, a4
    CHK     a2, 2
    T_END
    T_BEGIN 162
    li      t2, 0
    li      a2, 5
    c.beqz  a2, 91f
    li      t2, 1
91: CHK     t2, 1                  /* 5 != 0: branch not taken */
    T_END
    T_BEGIN 163
    li      t2, 0
    li      a2, 5
    c.bnez  a2, 91f
    li      t2, 1
91: CHK     t2, 0                  /* 5 != 0: branch taken */
    T_END
    T_BEGIN 164
    li      t2, 0
    c.j     91f
    li      t2, 1
91: CHK     t2, 0
    T_END
    T_BEGIN 165
    la      t0, 91f
    li      t2, 0
    c.jr    t0
    li      t2, 1
91: CHK     t2, 0
    T_END
    T_BEGIN 166
    la      t0, 91f
    li      t2, 0
    c.jalr  t0
    li      t2, 1
91: CHK     t2, 0
    T_END
    T_BEGIN 167
    c.nop
    li      t2, 1
    CHK     t2, 1
    T_END

/* ---- M-mode interrupts (CLINT) ---------------------------------------------- */
    la      t0, clint_flag
    ld      t2, 0(t0)
    beqz    t2, 7f                 /* no ACLINT (geek_soc64): skip both tests */
    T_BEGIN 170                  /* machine timer interrupt */
    li      t0, 0x2000000
    li      t2, 0x200BFF8
    ld      t1, 0(t2)
    addi    t1, t1, 500
    li      t2, 0x2004000
    sd      t1, 0(t2)
    la      t1, expect_cause
    li      t2, 0x8000000000000007
    sd      t2, 0(t1)
    la      t1, trap_seen
    sd      zero, 0(t1)
    li      t2, 1 << 7
    csrs    mie, t2
    csrsi   mstatus, 0x8
1:  la      t0, trap_seen
    ld      t2, 0(t0)
    beqz    t2, 1b
    csrci   mstatus, 0x8
    li      t2, 1 << 7
    csrc    mie, t2
    li      t0, 0x2000000
    li      t2, 0x2004000
    li      t1, -1                 /* disarm: mtimecmp = max */
    sd      t1, 0(t2)
    la      t1, trap_status
    ld      t2, 0(t1)
    srli    t2, t2, 11
    andi    t2, t2, 3
    CHK     t2, 3                  /* MPP was M */
    T_END
    T_BEGIN 171                  /* machine software interrupt via msip */
    li      t0, 0x2000000
    li      t1, 1
    sw      t1, 0(t0)
    la      t1, expect_cause
    li      t2, 0x8000000000000003
    sd      t2, 0(t1)
    la      t1, trap_seen
    sd      zero, 0(t1)
    li      t2, 1 << 3
    csrs    mie, t2
    csrsi   mstatus, 0x8
2:  la      t0, trap_seen
    ld      t2, 0(t0)
    beqz    t2, 2b
    csrci   mstatus, 0x8
    li      t2, 1 << 3
    csrc    mie, t2
    li      t0, 0x2000000
    sw      zero, 0(t0)
    la      t1, trap_seen
    ld      t2, 0(t1)
    CHK     t2, 1
    T_END
7:  /* resume here when CLINT tests are skipped */

/* ---- Sv39: enter S-mode ------------------------------------------------------ */
    call    pt_build
    la      t0, s_main
    csrw    mepc, t0
    csrr    t1, mstatus
    li      t2, ~0x1800
    and     t1, t1, t2
    li      t2, ~0x20000
    and     t1, t1, t2             /* MPRV = 0 (else M-mode stores check PMP as S) */
    li      t2, 0x800
    or      t1, t1, t2             /* MPP = S */
    li      t2, 1
    slli    t2, t2, 34
    or      t1, t1, t2             /* SXL = 2 (RV64), bits 35:34 - NOT 0x20000/MPRV! */
    csrw    mstatus, t1
    /* PMP grant covering 0..2^63: M-mode may not drop to S/U-mode without
     * PMP rules (spec requirement; QEMU faults the mret otherwise, and
     * OpenSBI would program these for a real boot). pmpaddr first: once
     * pmpcfg sets the L lock bit, pmpaddr writes are ignored. */
    li      t0, 0x0FFFFFFFFFFFFFFF /* NAPOT: 2^63 bytes from 0 */
    csrw    pmpaddr0, t0
    li      t0, 0x0F               /* R | W | X | A = NAPOT, L = 0 */
    csrw    pmpcfg0, t0
    /* S-mode page faults must be delegated to S or they escalate to M
     * (traps default to M-mode handling; medeleg routes them to stvec) */
    li      t0, (1 << 12) | (1 << 13) | (1 << 15)
    csrw    medeleg, t0
    li      t0, (8 << 60) | (0x80020000 >> 12) /* satp = Sv39, root at 0x80020000 */
    csrw    satp, t0
    sfence.vma
    mret
    /* not reached */
    j       fail_halt

/* ---- S-mode body (Sv39 active) ----------------------------------------------- */
s_main:
    li      sp, 0x80005F00         /* stack must stay inside mapped pages */
    /* 180: translated alias load VA 0x40000000 -> PA 0x80000000 */
    li      s0, 180
    li      t0, 0x40000000
    ld      t0, 0(t0)
    la      t1, dat_alias
    ld      t1, 0(t1)
    li      s3, 1
    beq     t0, t1, 1f
    li      s3, 0
1:  call    record
    /* 181: page fault on an unmapped VA, stval must carry the address */
    la      t0, expect_scause
    li      t1, 13
    sd      t1, 0(t0)
    la      t0, s_trap_seen
    sd      zero, 0(t0)
    li      t0, 0x60000000         /* VPN1 = 0x100: genuinely unmapped L1 slot */
    ld      t0, 0(t0)
    li      s0, 181
    la      t1, s_trap_seen
    ld      s3, 0(t1)
    call    record
    li      s0, 182
    la      t1, s_trap_tval
    ld      t2, 0(t1)
    li      s3, 1
    li      t0, 0x60000000
    beq     t2, t0, 2f
    li      s3, 0
2:  call    record
    /* 183: SFENCE.VMA really flushes - invalidate the leaf PTE for VA
     * 0x40001000 through its own alias (VA 0x40401008 = PTE at PA
     * 0x80025008), fence, then the VA must fault */
    li      t0, 0x40401008
    sd      zero, 0(t0)
    sfence.vma
    la      t0, expect_scause
    li      t1, 13
    sd      t1, 0(t0)
    la      t0, s_trap_seen
    sd      zero, 0(t0)
    li      t0, 0x40001000
    ld      t0, 0(t0)
    li      s0, 183
    la      t1, s_trap_seen
    ld      s3, 0(t1)
    call    record
    /* back to bare memory for the delegation tests */
    csrw    satp, zero
    sfence.vma
    la      t0, expect_cause
    li      t1, 9
    sd      t1, 0(t0)
    la      t0, m_ret_target
    la      t1, m_after_sv39
    sd      t1, 0(t0)
    ecall                          /* M handler: cause 9 -> m_after_sv39 */
    /* not reached */
    j       fail_halt

s_after_u:
    li      s0, 184
    la      t0, s_trap_seen
    ld      s3, 0(t0)
    call    record                 /* U-mode ecall was delegated to S */
    /* U-mode privileged CSR access must fault as illegal (cause 2, MPP = U) */
    la      t0, expect_cause
    li      t1, 2
    sd      t1, 0(t0)
    la      t0, trap_seen
    sd      zero, 0(t0)
    la      t0, ecall_u_ret
    la      t1, s_after_u2
    sd      t1, 0(t0)
    la      t0, u_csr
    csrw    sepc, t0
    li      t0, ~0x100
    csrrc   t1, sstatus, t0
    sret
    /* not reached */
    j       fail_halt

s_after_u2:
    li      s0, 185
    la      t0, trap_seen
    ld      s3, 0(t0)
    call    record
    li      s0, 186
    la      t0, s_trap_status
    ld      t1, 0(t0)
    srli    t1, t1, 8
    andi    t1, t1, 1
    li      s3, 1
    beqz    t1, 3f                 /* SPP must have been U (0) */
    li      s3, 0
3:  call    record
    /* 188: delegated S-mode interrupt. mtimecmp raises MTIP (bit 7) only,
     * which is not delegable; a bare-metal S-mode timer needs sstc's
     * stimecmp. RM0 instead injects SSIP by writing sip directly from
     * S-mode - standard privilege-spec mechanism, mideleg[1] routes it. */
    la      t0, expect_scause
    li      t1, 0x8000000000000001
    sd      t1, 0(t0)
    la      t0, s_trap_seen
    sd      zero, 0(t0)
    la      t0, expect_cause
    li      t1, 9
    sd      t1, 0(t0)
    la      t0, m_ret_target
    la      t1, m_resume2
    sd      t1, 0(t0)
    ecall                          /* M handler: cause 9 -> m_resume2 */
    /* not reached */
    j       fail_halt

u_main:
    ecall                          /* delegated to S-mode */
    j       fail_halt
    .p2align 2                     /* 4-byte aligned: m_trap's mepc[1] heuristic
                                    * only steps +2 for real compressed instrs */
u_csr:
    .option push
    .option norvc
    csrr    t0, mstatus            /* illegal in U-mode: 4-byte, step 4 */
    .option pop
    ecall                          /* delegated to S-mode: back to s_after_u2 */

/* ---- resumed in M-mode ------------------------------------------------------- */
m_after_sv39:
    /* 187: A/D bits pre-set in software (V R W X A D = 0x6F) survive the
     * S-mode translated accesses; the identity leaf PTE (LI[0], VA
     * 0x80000000) must still carry them */
    li      s0, 187
    li      t0, 0x80028000
    ld      t1, 0(t0)
    li      t2, 0x6F
    and     t0, t1, t2
    li      s3, 1
    beq     t0, t2, 4f
    li      s3, 0
4:  call    record

s_delegate_setup:
    la      t0, expect_scause
    li      t1, 8
    sd      t1, 0(t0)
    la      t0, s_trap_seen
    sd      zero, 0(t0)
    li      t0, 1 << 8
    csrw    medeleg, t0
    la      t0, ecall_u_ret
    la      t1, s_after_u
    sd      t1, 0(t0)
    la      t0, u_main
    csrw    sepc, t0
    li      t0, ~0x100
    csrrc   t1, sstatus, t0
    csrci   sstatus, 0x2           /* SPP = 0: sret lands in U-mode */
    sret
    /* not reached */
    j       fail_halt

m_resume2:    li      t1, (1 << 1) | (1 << 5) | (1 << 9)
    csrw    mideleg, t1
    li      t1, 1 << 1
    csrs    mie, t1                /* SSIE: delegated software interrupt */
    la      t0, s_timer_wait
    csrw    mepc, t0
    csrr    t1, mstatus
    li      t2, ~0x1800
    and     t1, t1, t2
    li      t2, 0x800
    or      t1, t1, t2
    csrw    mstatus, t1
    li      t0, ~0x2
    csrrc   t1, sstatus, t0        /* SIE off; s_timer_wait re-enables it */
    mret
    /* not reached */
    j       fail_halt

s_timer_wait:
    csrsi   sstatus, 0x2           /* SIE on: delegated interrupt may fire */
    li      t0, 1 << 1
    csrs    sip, t0                /* inject SSIP: taken at S-mode via mideleg[1] */
5:  la      t0, s_trap_seen
    ld      t1, 0(t0)
    beqz    t1, 5b
    csrci   sstatus, 0x2
    li      s0, 188
    li      s3, 1
    call    record
    la      t0, expect_cause
    li      t1, 9
    sd      t1, 0(t0)
    la      t0, m_ret_target
    la      t1, m_resume3
    sd      t1, 0(t0)
    ecall                          /* M handler: cause 9 -> m_resume3 */
    /* not reached */
    j       fail_halt

m_resume3:
    la      t0, clint_flag
    ld      t2, 0(t0)
    beqz    t2, 3f                 /* no ACLINT: nothing armed to disarm */
    li      t0, 0x2000000
    li      t2, 0x2004000
    li      t1, -1                 /* disarm: mtimecmp = max */
    sd      t1, 0(t2)
    sw      zero, 0(t0)
3:  csrw    mie, zero
    csrci   mstatus, 0x8
    csrw    mideleg, zero
    csrw    medeleg, zero
    j       probe_summary

u_trap_done:

/* ---- summary & exit ----------------------------------------------------------- */
probe_summary:
    la      a0, str_summary
    call    puts
    la      t0, tests
    ld      a0, 0(t0)
    call    puthex
    la      a0, str_pass
    call    puts
    la      t0, passes
    ld      a0, 0(t0)
    call    puthex
    la      a0, str_fail
    call    puts
    la      t0, fails
    ld      a0, 0(t0)
    call    puthex
    la      a0, str_nl
    call    puts

    li      t0, 0x80010000
    la      t1, tests
    ld      t2, 0(t1)
    sd      t2, 8(t0)
    la      t1, passes
    ld      t2, 0(t1)
    sd      t2, 16(t0)
    la      t1, fails
    ld      t2, 0(t1)
    sd      t2, 24(t0)
    li      t1, 0x444F4E45         /* "DONE" */
    sd      t1, 32(t0)

    la      t0, fails
    ld      t1, 0(t0)
    beqz    t1, good_exit
    li      t2, 200000
6:  addi    t2, t2, -1
    bnez    t2, 6b
    li      t0, 0x100000
    li      t1, 0x00015555         /* code 1, FINISHER_PASS */
    sw      t1, 0(t0)
7:  j       7b

good_exit:
    li      t2, 200000
8:  addi    t2, t2, -1
    bnez    t2, 8b
    li      t0, 0x100000
    li      t1, 0x00425555         /* code 66, FINISHER_PASS */
    sw      t1, 0(t0)
9:  j       9b

fail_halt:
    li      t2, 200000
10: addi    t2, t2, -1
    bnez    t2, 10b
    li      t0, 0x100000
    li      t1, 0x00013333         /* code 1, FINISHER_FAIL */
    sw      t1, 0(t0)
11: j       11b

/* ---- M-mode trap handler ------------------------------------------------------ */
    .p2align 2
m_trap:
    addi    sp, sp, -96
    sd      t0, 0(sp)
    sd      t1, 8(sp)
    sd      t2, 16(sp)
    sd      t3, 24(sp)
    sd      a0, 32(sp)
    sd      a1, 40(sp)
    sd      ra, 48(sp)
    sd      s1, 56(sp)
    sd      s2, 64(sp)
    csrr    t0, mcause
    csrr    t1, mepc
    csrr    t2, mtval
    csrr    t3, mstatus
    la      a0, expect_cause
    ld      a1, 0(a0)
    bne     t0, a1, m_unexpected
    la      a0, trap_seen
    li      a1, 1
    sd      a1, 0(a0)
    la      a0, trap_mepc
    sd      t1, 0(a0)
    la      a0, trap_tval
    sd      t2, 0(a0)
    la      a0, trap_status
    sd      t3, 0(a0)
    srli    a0, t0, 63             /* interrupt: keep mepc, ack the CLINT */
    beqz    a0, 1f
    la      a0, clint_flag
    ld      a0, 0(a0)
    beqz    a0, 2f                 /* no ACLINT: nothing to ack */
    li      a0, 0x2004000
    li      a1, -1                 /* mtimecmp = max: MTIP deasserted (0 = always pending!) */
    sd      a1, 0(a0)
    li      a0, 0x2000000          /* msip = 0: deassert MSIP */
    sw      zero, 0(a0)
    j       2f
1:  srli    a0, t1, 1              /* compressed PC: step 2 instead of 4 */
    andi    a0, a0, 1
    beqz    a0, 3f
    addi    t1, t1, 2
    j       4f
3:  addi    t1, t1, 4
4:  csrw    mepc, t1
2:  li      a0, 9                  /* S-mode ecall: return to M at m_ret_target */
    bne     t0, a0, 5f
    la      t1, m_ret_target
    ld      t1, 0(t1)
    csrw    mepc, t1
    csrr    t3, mstatus
    li      a1, ~0x1800
    and     t3, t3, a1
    li      a1, 0x1800             /* MPP = M */
    or      t3, t3, a1
    csrw    mstatus, t3
5:  ld      t0, 0(sp)
    ld      t1, 8(sp)
    ld      t2, 16(sp)
    ld      t3, 24(sp)
    ld      a0, 32(sp)
    ld      a1, 40(sp)
    ld      ra, 48(sp)
    ld      s1, 56(sp)
    ld      s2, 64(sp)
    addi    sp, sp, 96
    mret

m_unexpected:
    mv      s4, t0                 /* mcause (stash before puts clobbers) */
    mv      s5, t1                 /* mepc */
    mv      s6, t2                 /* mtval */
    la      a0, str_unexp
    call    puts
    mv      a0, s4
    call    puthex
    la      a0, str_space
    call    puts
    mv      a0, s5
    call    puthex
    la      a0, str_space
    call    puts
    mv      a0, s6
    call    puthex
    la      a0, str_space
    call    puts
    mv      a0, ra
    call    puthex
    la      a0, str_space
    call    puts
    mv      a0, sp
    call    puthex
    la      a0, str_space
    call    puts
    mv      a0, s11
    call    puthex
    la      a0, str_space
    call    puts
    mv      a0, s1
    call    puthex
    la      a0, str_nl
    call    puts
    mv      t0, s4
    mv      t1, s5
    mv      t2, s6
    la      a0, trap_mepc
    sd      t1, 0(a0)
    la      a0, trap_tval
    sd      t2, 0(a0)
    li      t0, 0x80010000
    li      t1, 0xDEADBEEF
    sd      t1, 32(t0)             /* unexpected-trap marker */
    li      t2, 200000
12: addi    t2, t2, -1
    bnez    t2, 12b
    li      t0, 0x100000
    li      t1, 0x00023333         /* code 2, FINISHER_FAIL */
    sw      t1, 0(t0)
13: j       13b

/* ---- S-mode trap handler ------------------------------------------------------ */
    .p2align 2
s_trap:
    li      sp, 0x80005F00
    addi    sp, sp, -64
    sd      t0, 0(sp)
    sd      t1, 8(sp)
    sd      t2, 16(sp)
    sd      t3, 24(sp)
    csrr    t0, scause
    csrr    t1, sepc
    csrr    t2, stval
    csrr    t3, sstatus
    la      a0, expect_scause
    ld      a1, 0(a0)
    bne     t0, a1, s_unexpected
    la      a0, s_trap_seen
    li      a1, 1
    sd      a1, 0(a0)
    la      a0, s_trap_sepc
    sd      t1, 0(a0)
    la      a0, s_trap_tval
    sd      t2, 0(a0)
    la      a0, s_trap_status
    sd      t3, 0(a0)
    srli    a0, t0, 63             /* interrupt: keep sepc, ack the source */
    beqz    a0, 1f
    li      a1, 1 << 1
    csrrc   zero, sip, a1          /* clear SSIP always (injected via sip) */
    la      a0, clint_flag
    ld      a0, 0(a0)
    beqz    a0, 2f                 /* no ACLINT: SSIP clear above suffices */
    li      a0, 0x2004000
    li      a1, -1                 /* mtimecmp = max: MTIP deasserted */
    sd      a1, 0(a0)
    j       2f
1:  addi    t1, t1, 4
    csrw    sepc, t1
2:  li      a0, 8                  /* U-mode ecall: return to S at ecall_u_ret */
    bne     t0, a0, 3f
    la      t1, ecall_u_ret
    ld      t1, 0(t1)
    csrw    sepc, t1
    csrr    t3, sstatus
    li      a1, ~0x100
    and     t3, t3, a1
    li      a1, 0x100              /* SPP = 1: sret lands in S-mode */
    or      t3, t3, a1
    csrw    sstatus, t3
3:  ld      t0, 0(sp)
    ld      t1, 8(sp)
    ld      t2, 16(sp)
    ld      t3, 24(sp)
    addi    sp, sp, 64
    sret

s_unexpected:
    li      t0, 0x80010000
    li      t1, 0xDEADC0DE
    sd      t1, 32(t0)             /* unexpected S-trap marker */
    li      t0, 0x100000
    li      t1, 0x00033333         /* code 3, FINISHER_FAIL */
    sw      t1, 0(t0)
14: j       14b

/* ---- helpers ------------------------------------------------------------------ */
record:                            /* s0 = id, s3 = pass flag */
    addi    sp, sp, -48
    sd      ra, 0(sp)
    sd      s4, 8(sp)
    sd      s5, 16(sp)
    sd      s6, 24(sp)
    la      s4, sig_cursor
    ld      s5, 0(s4)
    sd      s0, 0(s5)
    sd      s3, 8(s5)
    la      s6, chk_got
    ld      s6, 0(s6)
    sd      s6, 16(s5)
    la      s6, chk_exp
    ld      s6, 0(s6)
    sd      s6, 24(s5)
    addi    s5, s5, 32
    sd      s5, 0(s4)
    la      s4, tests
    ld      s5, 0(s4)
    addi    s5, s5, 1
    sd      s5, 0(s4)
    la      a0, str_tag
    call    puts
    mv      a0, s0
    call    puthex2
    la      a0, str_space
    call    puts
    beqz    s3, 1f
    la      a0, str_password
    call    puts
    la      s4, passes
    ld      s5, 0(s4)
    addi    s5, s5, 1
    sd      s5, 0(s4)
    j       2f
1:  la      a0, str_failword
    call    puts
    la      s4, chk_got
    ld      a0, 0(s4)
    call    puthex
    la      a0, str_got
    call    puts
    la      s4, chk_exp
    ld      a0, 0(s4)
    call    puthex
2:  la      a0, str_nl
    call    puts
    la      s4, tests
    ld      s5, 0(s4)
    li      t0, 0x80010000
    sd      s5, 8(t0)
    la      s4, passes
    ld      s5, 0(s4)
    sd      s5, 16(t0)
    la      s4, fails
    ld      s5, 0(s4)
    sd      s5, 24(t0)
    ld      ra, 0(sp)
    ld      s4, 8(sp)
    ld      s5, 16(sp)
    ld      s6, 24(sp)
    addi    sp, sp, 48
    ret

putc:                              /* a0 = char, preserved (leaf) */
    la      t0, uart_base
    ld      t0, 0(t0)
    beqz    t0, 3f
1:  lbu     t1, 5(t0)
    andi    t1, t1, 0x20
    beqz    t1, 1b
    sb      a0, 0(t0)
3:  ret

puts:                              /* a0 = NUL-terminated string */
    addi    sp, sp, -16
    sd      ra, 0(sp)
    mv      s11, a0
1:  lbu     a0, 0(s11)
    beqz    a0, 2f
    call    putc
    addi    s11, s11, 1
    j       1b
2:  ld      ra, 0(sp)
    addi    sp, sp, 16
    ret

puthex:                            /* a0 = 64-bit value */
    addi    sp, sp, -16
    sd      ra, 0(sp)
    mv      s11, a0
    li      t2, 16
1:  addi    t2, t2, -1
    slli    t1, t2, 2
    srl     t1, s11, t1
    andi    t1, t1, 0xF
    li      t3, 10
    bltu    t1, t3, 2f
    addi    t1, t1, 87
    j       3f
2:  addi    t1, t1, 48
3:  mv      a0, t1
    call    putc
    bnez    t2, 1b
    ld      ra, 0(sp)
    addi    sp, sp, 16
    ret

puthex2:                           /* a0 = small value, print low 8 bits */
    addi    sp, sp, -16
    sd      ra, 0(sp)
    mv      s11, a0
    li      t2, 2
4:  addi    t2, t2, -1
    slli    t1, t2, 2
    srl     t1, s11, t1
    andi    t1, t1, 0xF
    li      t3, 10
    bltu    t1, t3, 5f
    addi    t1, t1, 87
    j       6f
5:  addi    t1, t1, 48
6:  mv      a0, t1
    call    putc
    bnez    t2, 4b
    ld      ra, 0(sp)
    addi    sp, sp, 16
    ret

pt_build:                          /* Sv39 tables at fixed 0x80020000 */
    li      t0, 0x80020000
    li      t1, 36864              /* nine table pages: 20000..28FFF */
    add     t1, t0, t1
1:  sd      zero, 0(t0)
    addi    t0, t0, 8
    bltu    t0, t1, 1b
    /* root[0]->L1_0 (VA 0x00000000 window: UARTs), root[1]->L1_1 (VA
     * 0x40000000 window: alias tests), root[2]->L1_2 (VA 0x80000000
     * identity window). Each gets its own L1: the windows must not share
     * leaves (VA 0x101000 UART vs VA 0x40001000 need different PAs). */
    li      t2, 0x001              /* V only: bits 9-10 are RSW, must be zero */
    li      t1, 0x80021000 >> 12
    slli    t1, t1, 10
    add     t2, t2, t1             /* 0x20008401 */
    li      t0, 0x80020000         /* root */
    sd      t2, 0(t0)              /* root[0] -> L1_0 */
    li      t2, 0x001
    li      t1, 0x80024000 >> 12
    slli    t1, t1, 10
    add     t2, t2, t1             /* 0x20009001 */
    sd      t2, 8(t0)              /* root[1] -> L1_1 */
    li      t2, 0x001
    li      t1, 0x80027000 >> 12
    slli    t1, t1, 10
    add     t2, t2, t1             /* 0x20009C01 */
    sd      t2, 16(t0)             /* root[2] -> L1_2 */
    /* L1_0[0] -> LU (VA 0x101000, geek_soc64 UART), L1_0[8] -> LV (VA
     * 0x10000000, virt UART) */
    li      t2, 0x001
    li      t1, 0x80022000 >> 12
    slli    t1, t1, 10
    add     t2, t2, t1
    li      t0, 0x80021000         /* L1_0 */
    sd      t2, 0(t0)              /* L1_0[0] */
    li      t2, 0x001
    li      t1, 0x80023000 >> 12
    slli    t1, t1, 10
    add     t2, t2, t1
    sd      t2, 0x400(t0)          /* L1_0[128]: VPN1 of VA 0x10000000 */
    /* LU[0x101] -> PA 0x101000 (VA 0x101000: VPN0 = 0x101, byte offset
     * 0x808), V R W A D */
    li      t0, 0x80022000         /* LU */
    li      t2, 0x101
    slli    t2, t2, 10
    li      t1, 0x67               /* V R W A D (no X, no U) */
    or      t2, t2, t1
    li      t3, 0x800
    add     t3, t3, t0
    sd      t2, 8(t3)              /* LU[0x101] at byte offset 0x808 */
    /* LV[0] -> PA 0x10000000 (VA 0x10000000) */
    li      t0, 0x80023000         /* LV */
    li      t2, 0x10000
    slli    t2, t2, 10
    or      t2, t2, t1
    sd      t2, 0(t0)
    /* L1_1[0] -> LA (VA 0x40000000/0x40001000), L1_1[2] -> LB (PTE alias) */
    li      t2, 0x001
    li      t1, 0x80025000 >> 12
    slli    t1, t1, 10
    add     t2, t2, t1
    li      t0, 0x80024000         /* L1_1 */
    sd      t2, 0(t0)              /* L1_1[0] */
    li      t2, 0x001
    li      t1, 0x80026000 >> 12
    slli    t1, t1, 10
    add     t2, t2, t1
    sd      t2, 16(t0)             /* L1_1[2] */
    /* LA[0] -> PA 0x80000000 (VA 0x40000000), LA[1] -> PA 0x80001000
     * (VA 0x40001000) */
    li      t0, 0x80025000         /* LA */
    li      t2, 0x80000
    slli    t2, t2, 10
    li      t1, 0x67
    or      t2, t2, t1
    sd      t2, 0(t0)
    li      t2, 0x80001
    slli    t2, t2, 10
    or      t2, t2, t1
    sd      t2, 8(t0)
    /* LB[1] -> PA 0x80025000: maps the LA PTE page itself, so VA 0x40401008
     * is the PTE covering VA 0x40001000 (T183) */
    li      t0, 0x80026000         /* LB */
    li      t2, 0x80025
    slli    t2, t2, 10
    or      t2, t2, t1
    sd      t2, 8(t0)
    /* L1_2[0] -> LI */
    li      t2, 0x001
    li      t1, 0x80028000 >> 12
    slli    t1, t1, 10
    add     t2, t2, t1
    li      t0, 0x80027000         /* L1_2 */
    sd      t2, 0(t0)
    /* LI identity: VA 0x80000000..0x80007FFF (code/data/stack) + sig pages,
     * V R W X A D; no U bit: S-mode may not execute user pages */
    li      t0, 0x80028000         /* LI */
    li      t1, 0x6F
    li      t3, 0
2:  li      t2, 0x80000
    add     t2, t2, t3             /* PPN of PA 0x80000000 + i*4K */
    slli    t2, t2, 10
    or      t2, t2, t1
    slli    t5, t3, 3
    add     t5, t5, t0
    sd      t2, 0(t5)
    addi    t3, t3, 1
    li      t6, 8
    bltu    t3, t6, 2b
    li      t3, 0x10               /* VPN0 = 0x10: VA 0x80010000 (NOT 0x100!) */
    li      t2, 0x80010
    slli    t2, t2, 10
    or      t2, t2, t1
    slli    t5, t3, 3
    add     t5, t5, t0
    sd      t2, 0(t5)              /* VA 0x80010000..0x80011FFF: signature page */
    li      t3, 0x11               /* VPN0 = 0x11: VA 0x80011000 (sig area spans two pages) */
    li      t2, 0x80011
    slli    t2, t2, 10
    or      t2, t2, t1
    slli    t5, t3, 3
    add     t5, t5, t0
    sd      t2, 0(t5)
    la      t0, dat_alias
    la      t1, _start
    ld      t2, 0(t1)
    sd      t2, 0(t0)
    ret

/* ---- data --------------------------------------------------------------------- */
    .section .data
    .p2align 3
dat:           .dword 0, 0
dat_alias:     .dword 0, 0
jit:           .dword 0, 0
tests:         .dword 0
passes:        .dword 0
fails:         .dword 0
sig_cursor:    .dword 0
uart_base:     .dword 0
expect_cause:  .dword 0
trap_seen:     .dword 0
trap_mepc:     .dword 0
trap_tval:     .dword 0
trap_status:   .dword 0
expect_scause: .dword 0
s_trap_seen:   .dword 0
s_trap_sepc:   .dword 0
s_trap_tval:   .dword 0
s_trap_status: .dword 0
ecall_u_ret:   .dword 0
m_ret_target:  .dword 0
chk_got:       .dword 0
chk_exp:       .dword 0
clint_flag:    .dword 0
uart_cand:     .dword 0x10000000, 0x101000, 0

str_banner:   .asciz "RM0 support-matrix probe: RV64IMAC + M/S + Sv39\r\n"
str_summary:  .asciz "RM0 summary tests="
str_pass:     .asciz " pass="
str_fail:     .asciz " fail="
str_tag:      .asciz "RM0 T"
str_space:    .asciz " "
str_password: .asciz "PASS"
str_failword: .asciz "FAIL got="
str_got:      .asciz " exp="
str_unexp:    .asciz "RM0 UNEXPECTED cause/epc/tval/ra/sp/s11/s1="
str_nl:       .asciz "\r\n"
