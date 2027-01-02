/* ---------------------------------------------------------------------------
 * geek-soc RM1 bare-metal directed RV64I probe
 *
 * Compiled with: riscv64-elf-as -march=rv64i -mabi=lp64 -mno-relax
 * 54 directed tests: IDs T1..T40 and T42..T53 follow RM0 TEST_INVENTORY.md one-to-one
 * (T41 fence.i is Zifencei -> skipped in RM1), plus T54 (x0 hardwired zero)
 * and T55 (negative immediate sign extension).
 *
 * Signature block at 0x80010000 (RM0 convention, 32 bytes per test):
 *   +0  magic 0x524D315350524F42 ("RM1SPROB")
 *   +8  tests (54: T1..T40, T42..T53, T54, T55)
 *   +16 passes
 *   +24 fails
 *   +32 done 0x444F4E45
 *   +40 + 32*id: [id][pass][got][exp] (4 x 64-bit little-endian words)
 *
 * Exit contract: sifive test finisher at 0x00100000,
 *   0x00425555 -> QEMU exit 66 / RTL exit 66 (all pass)
 *   0x00015555 -> QEMU exit 1  / RTL exit 1  (any fail)
 * --------------------------------------------------------------------------- */

    .section .text
    .globl _start
_start:
    li      s0, 0x80010000          /* signature base */
    li      s1, 0                   /* passes */
    li      s2, 0                   /* fails */

    /* got in s3; exp immediate; writes [id][pass][got][exp] */
    .macro CHECK id, exp
    addi    t1, s0, 40 + (\id)*32
    li      t2, \id
    sd      t2, 0(t1)
    li      t3, \exp
    sd      s3, 16(t1)
    sd      t3, 24(t1)
    beq     s3, t3, .Lpass_\id
    sd      zero, 8(t1)
    addi    s2, s2, 1
    j       .Lend_\id
.Lpass_\id:
    li      t4, 1
    sd      t4, 8(t1)
    addi    s1, s1, 1
.Lend_\id:
    .endm

    /* ---- U-type ------------------------------------------------------------ */
    T1:
    lui     t0, 0x12345
    mv      s3, t0
    CHECK   1, 0x12345000

    T2:
2:  auipc   t0, 0
    la      t2, 2b
    sub     s3, t0, t2
    CHECK   2, 0

    /* ---- I-type ALU (9) ---------------------------------------------------- */
    li      t0, 5
    addi    t0, t0, -1
    mv      s3, t0
    CHECK   3, 4

    li      t0, -1
    slti    t0, t0, 0
    mv      s3, t0
    CHECK   4, 1

    li      t0, -1
    sltiu   t0, t0, 1
    mv      s3, t0
    CHECK   5, 0

    li      t0, 0xFF
    andi    t0, t0, 0x0F
    mv      s3, t0
    CHECK   6, 0x0F

    li      t0, 0xF0
    ori     t0, t0, 0x0F
    mv      s3, t0
    CHECK   7, 0xFF

    li      t0, 0xFF
    xori    t0, t0, 0x0F
    mv      s3, t0
    CHECK   8, 0xF0

    li      t0, 1
    slli    t0, t0, 40
    mv      s3, t0
    CHECK   9, 0x10000000000

    li      t0, 0x8000000000000000
    srli    t0, t0, 63
    mv      s3, t0
    CHECK   10, 1

    li      t0, -8
    srai    t0, t0, 3
    mv      s3, t0
    CHECK   11, -1

    /* ---- W-immediate ALU (4) ----------------------------------------------- */
    li      t0, 0x100000005
    addiw   t0, t0, 0
    mv      s3, t0
    CHECK   12, 5

    li      t0, 1
    slliw   t0, t0, 31
    mv      s3, t0
    CHECK   13, -2147483648

    li      t0, 0xFFFFFFFF80000000
    srliw   t0, t0, 31
    mv      s3, t0
    CHECK   14, 1

    li      t0, 0xFFFFFFFF80000000
    sraiw   t0, t0, 31
    mv      s3, t0
    CHECK   15, -1

    /* ---- R-type ALU (10) --------------------------------------------------- */
    li      t0, 7
    li      t2, 5
    add     t0, t0, t2
    mv      s3, t0
    CHECK   16, 12

    li      t0, 7
    li      t2, 5
    sub     t0, t0, t2
    mv      s3, t0
    CHECK   17, 2

    li      t0, 1
    li      t2, 7
    sll     t0, t0, t2
    mv      s3, t0
    CHECK   18, 128

    li      t0, -1
    li      t2, 1
    slt     t0, t0, t2
    mv      s3, t0
    CHECK   19, 1

    li      t0, -1
    li      t2, 1
    sltu    t0, t0, t2
    mv      s3, t0
    CHECK   20, 0

    li      t0, 0xF0
    li      t2, 0x0F
    xor     t0, t0, t2
    mv      s3, t0
    CHECK   21, 0xFF

    li      t0, 0x8000000000000000
    li      t2, 60
    srl     t0, t0, t2
    mv      s3, t0
    CHECK   22, 8

    li      t0, -16
    li      t2, 2
    sra     t0, t0, t2
    mv      s3, t0
    CHECK   23, -4

    li      t0, 0xF0
    li      t2, 0x0F
    or      t0, t0, t2
    mv      s3, t0
    CHECK   24, 0xFF

    li      t0, 0xFF
    li      t2, 0x0F
    and     t0, t0, t2
    mv      s3, t0
    CHECK   25, 0x0F

    /* ---- W-register ALU (5) ------------------------------------------------ */
    li      t0, -1
    li      t2, 1
    addw    t0, t0, t2
    mv      s3, t0
    CHECK   26, 0

    li      t0, 0
    li      t2, 1
    subw    t0, t0, t2
    mv      s3, t0
    CHECK   27, -1

    li      t0, 1
    li      t2, 31
    sllw    t0, t0, t2
    mv      s3, t0
    CHECK   28, -2147483648

    li      t0, 0xFFFFFFFF80000000
    li      t2, 31
    srlw    t0, t0, t2
    mv      s3, t0
    CHECK   29, 1

    li      t0, 0xFFFFFFFF80000000
    li      t2, 31
    sraw    t0, t0, t2
    mv      s3, t0
    CHECK   30, -1

    /* ---- Branches (7): T31..T37, RM0 ID map -------------------------------- */
    .macro BTEST id, ins, v1, v2, exp
    li      t0, \v1
    li      t2, \v2
    li      t3, 0
    \ins    t0, t2, .Lbt_\id
    j       .Lbe_\id
.Lbt_\id:
    li      t3, 1
.Lbe_\id:
    mv      s3, t3
    CHECK   \id, \exp
    .endm
    BTEST   31, beq,  5, 5, 1
    BTEST   32, beq,  5, 6, 0
    BTEST   33, bne,  5, 6, 1
    BTEST   34, blt, -1, 1, 1
    BTEST   35, bge,  1, 1, 1
    BTEST   36, bltu, -1, 1, 0
    BTEST   37, bgeu, -1, 1, 1

    /* ---- JAL / JALR / FENCE ------------------------------------------------ */
    la      t3, .Ljal96
    jal     t1, jal_target
.Ljal96:
    j       rm1_finisher_fail
jal_target:
    sub     s3, t1, t3
    CHECK   38, 0

    la      t0, jalr_target
    la      t3, .Ljalr96
    jalr    t1, 0(t0)
.Ljalr96:
    j       rm1_finisher_fail
jalr_target:
    sub     s3, t1, t3
    CHECK   39, 0

    fence
    li      s3, 0x55
    CHECK   40, 0x55
    /* T41 (fence.i) belongs to Zifencei, out of RM1 scope. */

    /* ---- Loads / stores (12): T42..T53 ------------------------------------- */
    .macro LDTEST id, ldop, off, exp
    la      t2, dat
    li      t0, 0x8000000000000000
    sd      t0, 0(t2)
    \ldop   t1, \off(t2)
    mv      s3, t1
    CHECK   \id, \exp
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
    la      t2, dat
    sd      zero, 0(t2)
    li      t0, \val
    \stop   t0, 0(t2)
    ld      s3, 0(t2)
    CHECK   \id, \exp
    .endm
    STTEST  50, sb, 0x5A, 0x5A
    STTEST  51, sh, 0xBEEF, 0xBEEF
    STTEST  52, sw, 0xDEADBEEF, 0xDEADBEEF
    STTEST  53, sd, 0x1122334455667788, 0x1122334455667788

    /* ---- RM1 extra directed cases ------------------------------------------ */
    /* T54: x0 must stay zero against I-type, R-type and U-type writes. */
    li      t0, 0xDEADBEEF
    addi    zero, t0, 1
    add     zero, t0, t0
    lui     zero, 0x12345
    addi    s3, zero, 5
    CHECK   54, 5

    /* T55: 12-bit negative immediate sign extension. */
    li      t0, 100
    addi    t0, t0, -2048
    li      t1, -1948
    sub     s3, t0, t1
    CHECK   55, 0

    /* ---- Signature header + finisher --------------------------------------- */
    li      t0, 0x524D315350524F42
    sd      t0, 0(s0)
    li      t0, 54
    sd      t0, 8(s0)
    sd      s1, 16(s0)
    sd      s2, 24(s0)
    li      t0, 0x444F4E45
    sd      t0, 32(s0)

    li      t0, 0x00015555
    bnez    s2, rm1_finisher
    li      t0, 0x00425555
rm1_finisher:
    li      t1, 0x00100000
    sd      t0, 0(t1)
1:  j       1b

rm1_finisher_fail:
    li      t0, 0x00023333
    li      t1, 0x00100000
    sd      t0, 0(t1)
1:  j       1b

    .section .rodata
    .balign 8
dat:
    .dword 0
