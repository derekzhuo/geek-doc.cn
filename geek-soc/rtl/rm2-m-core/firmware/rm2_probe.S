/* ---------------------------------------------------------------------------
 * geek-soc RM2 bare-metal directed RV64IM probe
 *
 * Compiled with: riscv64-elf-as -march=rv64im -mabi=lp64 -mno-relax
 * 79 directed tests: T1..T40, T42..T53, T54, T55 are the exact RM1 RV64I
 * regression (54 cases, same IDs/expected values/offsets); T56..T80 are 25 new
 * RV64M cases covering all 8 mul/div/rem instructions and their RISC-V
 * divide-by-zero / INT64_MIN overflow boundaries.
 *
 * Signature block at 0x80010000 (ABI-compatible with RM0/RM1, 32 bytes/test):
 *   +0  magic 0x524D325350524F42 ("RM2SPROB", version tag for RV64IM probe)
 *   +8  tests (79: 54 RV64I + 25 RV64M)
 *   +16 passes
 *   +24 fails
 *   +32 done 0x444F4E45
 *   +40 + 32*id: [id][pass][got][exp] (4 x 64-bit little-endian words)
 *
 * Exit contract (unchanged from RM0/RM1): sifive finisher at 0x00100000,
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
    /* 40 + id*32 exceeds the signed 12-bit addi range once id >= 63:
       materialize the offset with li + add instead of addi. */
    li      t1, 40 + (\id)*32
    add     t1, s0, t1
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

    /* ---- RV64M: mul / mulh / mulhsu / mulhu (T56..T69) --------------------- */
    /* T56: mul 7 * -6 = -42 */
    li      t0, 7
    li      t2, -6
    mul     s3, t0, t2
    CHECK   56, 0xFFFFFFFFFFFFFFD6

    /* T57: mul wraps modulo 2^64 (INT64_MIN * 2 = 0) */
    li      t0, 0x8000000000000000
    li      t2, 2
    mul     s3, t0, t2
    CHECK   57, 0

    /* T58: mul by zero */
    li      t0, 0x123456789ABCDEF0
    li      t2, 0
    mul     s3, t0, t2
    CHECK   58, 0

    /* T59: mul -1 * -1 = 1 */
    li      t0, -1
    li      t2, -1
    mul     s3, t0, t2
    CHECK   59, 1

    /* T60: mulh signed max * max */
    li      t0, 0x7FFFFFFFFFFFFFFF
    li      t2, 0x7FFFFFFFFFFFFFFF
    mulh    s3, t0, t2
    CHECK   60, 0x3FFFFFFFFFFFFFFF

    /* T61: mulh -1 * -1 high = 0 */
    li      t0, -1
    li      t2, -1
    mulh    s3, t0, t2
    CHECK   61, 0

    /* T62: mulh -1 * 1 high = -1 */
    li      t0, -1
    li      t2, 1
    mulh    s3, t0, t2
    CHECK   62, 0xFFFFFFFFFFFFFFFF

    /* T63: mulh INT64_MIN * INT64_MIN = 2^126 */
    li      t0, 0x8000000000000000
    li      t2, 0x8000000000000000
    mulh    s3, t0, t2
    CHECK   63, 0x4000000000000000

    /* T64: mulhsu signed(-1) * unsigned(2^64-1) */
    li      t0, -1
    li      t2, 0xFFFFFFFFFFFFFFFF
    mulhsu  s3, t0, t2
    CHECK   64, 0xFFFFFFFFFFFFFFFF

    /* T65: mulhsu 2 * unsigned(2^63) = 2^64 */
    li      t0, 2
    li      t2, 0x8000000000000000
    mulhsu  s3, t0, t2
    CHECK   65, 1

    /* T66: mulhsu INT64_MIN * unsigned(2^64-1) */
    li      t0, 0x8000000000000000
    li      t2, 0xFFFFFFFFFFFFFFFF
    mulhsu  s3, t0, t2
    CHECK   66, 0x8000000000000000

    /* T67: mulhu unsigned max * max */
    li      t0, 0xFFFFFFFFFFFFFFFF
    li      t2, 0xFFFFFFFFFFFFFFFF
    mulhu   s3, t0, t2
    CHECK   67, 0xFFFFFFFFFFFFFFFE

    /* T68: mulhu unsigned(2^63) * 2 = 2^64 */
    li      t0, 0x8000000000000000
    li      t2, 2
    mulhu   s3, t0, t2
    CHECK   68, 1

    /* T69: mulhu unsigned(2^63) * unsigned(2^63) = 2^126 */
    li      t0, 0x8000000000000000
    li      t2, 0x8000000000000000
    mulhu   s3, t0, t2
    CHECK   69, 0x4000000000000000

    /* ---- RV64M: div / divu / rem / remu (T70..T80) ------------------------- */
    /* T70: div -42 / 7 = -6 */
    li      t0, -42
    li      t2, 7
    div     s3, t0, t2
    CHECK   70, 0xFFFFFFFFFFFFFFFA

    /* T71: div truncates toward zero: -7 / 2 = -3 */
    li      t0, -7
    li      t2, 2
    div     s3, t0, t2
    CHECK   71, 0xFFFFFFFFFFFFFFFD

    /* T72: div by zero returns all ones (-1) */
    li      t0, 12345
    li      t2, 0
    div     s3, t0, t2
    CHECK   72, 0xFFFFFFFFFFFFFFFF

    /* T73: div overflow INT64_MIN / -1 returns INT64_MIN */
    li      t0, 0x8000000000000000
    li      t2, -1
    div     s3, t0, t2
    CHECK   73, 0x8000000000000000

    /* T74: divu unsigned max / 2 */
    li      t0, 0xFFFFFFFFFFFFFFFF
    li      t2, 2
    divu    s3, t0, t2
    CHECK   74, 0x7FFFFFFFFFFFFFFF

    /* T75: divu by zero returns all ones */
    li      t0, 0xDEADBEEFCAFEBABE
    li      t2, 0
    divu    s3, t0, t2
    CHECK   75, 0xFFFFFFFFFFFFFFFF

    /* T76: rem sign follows dividend: -7 % 2 = -1 */
    li      t0, -7
    li      t2, 2
    rem     s3, t0, t2
    CHECK   76, 0xFFFFFFFFFFFFFFFF

    /* T77: rem by zero returns dividend */
    li      t0, -999
    li      t2, 0
    rem     s3, t0, t2
    CHECK   77, 0xFFFFFFFFFFFFFC19

    /* T78: rem overflow INT64_MIN % -1 = 0 */
    li      t0, 0x8000000000000000
    li      t2, -1
    rem     s3, t0, t2
    CHECK   78, 0

    /* T79: remu unsigned max % 10 = 5 */
    li      t0, 0xFFFFFFFFFFFFFFFF
    li      t2, 10
    remu    s3, t0, t2
    CHECK   79, 5

    /* T80: remu by zero returns dividend */
    li      t0, 0xFEEDFACE12345678
    li      t2, 0
    remu    s3, t0, t2
    CHECK   80, 0xFEEDFACE12345678

    /* ---- Signature header + finisher --------------------------------------- */
    li      t0, 0x524D325350524F42
    sd      t0, 0(s0)
    li      t0, 79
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
