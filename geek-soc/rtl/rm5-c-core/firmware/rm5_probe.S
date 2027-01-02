/* ---------------------------------------------------------------------------
 * geek-soc RM5 bare-metal directed RV64IMAC probe (RM4 195-case regression + 32 RV64C cases)
 *
 * Compiled with: riscv64-elf-as -march=rv64imac_zicsr -mabi=lp64 -mno-relax
 * 227 directed tests: T1..T195 exact RM4 regression (under .option norvc), T196..T227 RV64C (under .option rvc); T1..T40, T42..T80 are the exact RM2 RV64IM regression
 * (79 cases, T41 fence.i skipped); T81..T129 are the exact 49 RM3 Zicsr / CSR
 * field / ecall / illegal-instruction / mret / interrupt cases; T130..T195 are
 * 66 new RV64A cases (all 18 AMOs .w/.d old+new, signed/unsigned min/max,
 * LR/SC success/consumption/address-mismatch/other-store/AMO/size mismatch,
 * word sign-extension, aq/rl ordering-bit encodings).
 *
 * Signature block at 0x80010000 (ABI-compatible with RM0/RM1/RM2, 32B/test):
 *   +0  magic 0x524D355350524F42 ("RM5SPROB")
 *   +8  tests (227)
 *   +16 passes
 *   +24 fails
 *   +32 done 0x444F4E45
 *   +40 + 32*id: [id][pass][got][exp] (4 x 64-bit little-endian words)
 *
 * Exit contract (unchanged): sifive finisher at 0x00100000,
 *   0x00425555 -> QEMU exit 66 / RTL exit 66 (all pass)
 *   0x00015555 -> QEMU exit 1  / RTL exit 1  (any fail)
 * --------------------------------------------------------------------------- */

    .section .text
    .option norvc                   /* RM4 195-case regression: 32-bit only */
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


    /* ======================================================================= */
    /* RM3: Zicsr 6 instructions on mscratch (T81..T94)                       */
    /* ======================================================================= */
    li      t0, 0xA5A5A5A5A5A5A5A5
    csrrw   zero, mscratch, t0
    li      t0, 0x5A5A5A5A5A5A5A5A
    csrrw   s3, mscratch, t0          /* rd gets OLD value, CSR gets new */
    CHECK   81, 0xA5A5A5A5A5A5A5A5

    csrr    s3, mscratch
    CHECK   82, 0x5A5A5A5A5A5A5A5A

    li      t0, 0x1122334455667788
    csrrw   zero, mscratch, t0        /* rd=x0 suppresses read, NOT write */
    csrr    s3, mscratch
    CHECK   83, 0x1122334455667788

    li      t0, 0x0F0F0F0F0F0F0F0F
    csrrs   s3, mscratch, t0          /* set bits, rd gets old value */
    CHECK   84, 0x1122334455667788
    csrr    s3, mscratch
    CHECK   85, 0x1F2F3F4F5F6F7F8F

    csrrs   s3, mscratch, zero        /* rs1=x0: pure read, no CSR write */
    CHECK   86, 0x1F2F3F4F5F6F7F8F
    csrr    s3, mscratch
    CHECK   87, 0x1F2F3F4F5F6F7F8F

    li      t0, 0xF0F0F0F0F0F0F0F0
    csrrc   s3, mscratch, t0          /* clear bits, rd gets old value */
    CHECK   88, 0x1F2F3F4F5F6F7F8F
    csrr    s3, mscratch
    CHECK   89, 0x0F0F0F0F0F0F0F0F

    csrrwi  s3, mscratch, 0x1F        /* 5-bit zimm zero-extended */
    CHECK   90, 0x0F0F0F0F0F0F0F0F
    csrr    s3, mscratch
    CHECK   91, 0x1F

    csrrsi  s3, mscratch, 0           /* zimm=0: pure read */
    CHECK   92, 0x1F
    csrrci  s3, mscratch, 0x1F        /* clear low 5 bits */
    CHECK   93, 0x1F
    csrr    s3, mscratch
    CHECK   94, 0

    /* ======================================================================= */
    /* RM3: CSR field masks & read-only CSRs (T95..T105)                       */
    /* ======================================================================= */
    csrr    s3, mstatus               /* reset: MIE=0, MPIE=1, MPP=M(11) */
    CHECK   95, 0x1880
    li      t0, 0x8
    csrrw   s3, mstatus, t0           /* returns old mstatus */
    CHECK   96, 0x1880
    csrr    s3, mstatus               /* csrrw clears MPIE; MPP stays hardwired M */
    CHECK   97, 0x1808
    li      t0, -1
    csrrw   zero, mstatus, t0         /* unsupported bits are WARL-zero */
    csrr    s3, mstatus
    CHECK   98, 0x1888
    csrrw   zero, mstatus, zero       /* disarm MIE before enabling mip/mie */

    csrr    s3, mhartid
    CHECK   99, 0

    csrr    s3, mie
    CHECK   100, 0
    li      t0, 0x888
    csrrw   zero, mie, t0             /* MSIE(bit3) unimplemented */
    csrr    s3, mie
    CHECK   101, 0x880
    li      t0, -1
    csrrw   zero, mip, t0             /* only MTIP/MEIP writable */
    csrr    s3, mip
    CHECK   102, 0x880
    csrrw   zero, mip, zero           /* disarm pending before trap tests */
    li      t0, 0xDEADBEEF
    csrrw   zero, mtvec, t0           /* DIRECT mode: low 2 bits clear */
    csrr    s3, mtvec
    CHECK   103, 0xDEADBEEC

    csrr    t0, instret               /* instret advances per instruction */
    csrr    t1, instret
    sub     s3, t1, t0
    CHECK   104, 1
    csrr    t0, cycle                 /* cycle==instret+1 before any trap */
    csrr    t1, cycle
    sub     s3, t1, t0
    CHECK   105, 1

    /* ======================================================================= */
    /* Install trap handler: mscratch holds ctx pointer, mtvec = DIRECT entry  */
    /* ======================================================================= */
    la      s5, trap_ctx
    csrrw   zero, mscratch, s5
    la      t0, .Ltrap_handler
    csrrw   zero, mtvec, t0
    sd      zero, 56(s5)              /* trap_count = 0 */

    /* ---- ecall #1: MIE=1,MPIE=1 -> at trap MIE=0,MPIE=1; mret restores ---- */
    li      t0, 0x8
    csrrs   zero, mstatus, t0         /* MIE = 1 */
.Lecall_site:
    ecall
.Lafter_ecall:
    ld      s3, 24(s5)                /* mcause */
    CHECK   106, 11
    ld      s3, 40(s5)                /* mtval = 0 for ecall */
    CHECK   107, 0
    la      t0, .Lecall_site
    ld      s3, 32(s5)                /* mepc = ecall PC */
    sub     s3, s3, t0
    CHECK   108, 0
    ld      s3, 48(s5)                /* mstatus at trap: MIE cleared */
    CHECK   109, 0x1880
    csrr    s3, mstatus               /* after mret: MIE <- MPIE=1, MPIE <- 1 */
    CHECK   110, 0x1888
    ld      s3, 56(s5)
    CHECK   111, 1

    /* ---- ecall #2: MIE=0,MPIE=0 -> mret keeps MIE=0, sets MPIE=1 --------- */
    li      t0, 0x88
    csrrc   zero, mstatus, t0         /* clear MIE and MPIE -> 0x1800 */
    csrr    s3, mstatus
    CHECK   112, 0x1800
.Lecall_site2:
    ecall
.Lafter_ecall2:
    ld      s3, 48(s5)                /* at trap: MPIE <- MIE(0) */
    CHECK   113, 0x1800
    csrr    s3, mstatus               /* after mret: MIE <- 0, MPIE <- 1 */
    CHECK   114, 0x1880
    ld      s3, 56(s5)
    CHECK   115, 2

    /* ---- Illegal instruction traps: cause=2, mtval=instruction word ------ */
    la      t0, .Lbad_csr
    lwu     t1, 0(t0)
    sd      t1, 64(s5)                /* expected mtval for bad CSR access */
.Lbad_csr:
    csrr    s3, 0x777                 /* unimplemented CSR address */
.Lafter_bad_csr:
    ld      s3, 24(s5)
    CHECK   116, 2
    ld      s3, 40(s5)
    ld      t1, 64(s5)
    sub     s3, s3, t1                /* mtval == faulting instruction word */
    CHECK   117, 0

.Lbad_ro:
    csrrw   zero, mhartid, t0         /* write to read-only CSR */
.Lafter_bad_ro:
    ld      s3, 24(s5)
    CHECK   118, 2
    ld      s3, 40(s5)
    la      t0, .Lbad_ro
    lwu     t1, 0(t0)
    sub     s3, s3, t1
    CHECK   119, 0

.Lbad_funct7:
    .word   0x0E0000B3                /* R-type with invalid funct7=0000111 */
.Lafter_bad_funct7:
    ld      s3, 24(s5)
    CHECK   120, 2

.Lbad_opcode:
    .word   0x0000000B                /* unmapped opcode=0001011 */
.Lafter_bad_opcode:
    ld      s3, 24(s5)
    CHECK   121, 2

.Lebreak:
    ebreak
.Lafter_ebreak:
    ld      s3, 24(s5)
    CHECK   122, 3
    ld      s3, 56(s5)
    CHECK   123, 7

    /* ---- Interrupt: mip.MTIP & mie.MTIE & mstatus.MIE -> cause 0x8000..7 - */
    li      t0, -1
    csrrc   zero, mip, t0             /* clear all software-injected pending */
    li      t0, 0x80
    csrrs   zero, mie, t0             /* MTIE = 1 */
    li      t0, 0x8
    csrrs   zero, mstatus, t0         /* MIE = 1 */
    li      t0, 0x80
    csrrs   zero, mip, t0             /* MTIP = 1: next boundary takes trap */
.Lint_resume:
    ld      s3, 24(s5)                /* mcause = interrupt + cause 7 */
    CHECK   124, 0x8000000000000007
    la      t0, .Lint_resume
    ld      s3, 32(s5)                /* mepc points here (no +4) */
    sub     s3, s3, t0
    CHECK   125, 0
    ld      s3, 40(s5)
    CHECK   126, 0                    /* mtval = 0 on interrupt */
    ld      s3, 56(s5)
    CHECK   127, 8
    csrr    s3, mie
    CHECK   128, 0x880
    csrr    s3, mip
    CHECK   129, 0                    /* handler acknowledged MTIP */

    /* ======================================================================= */
    /* RM4: RV64A directed cases T130..T195 (no extra traps: TRAP_EVENTS = 8)  */
    /* ======================================================================= */
    /* AMO .w: rd receives sign-extended OLD 32-bit word; rs2 high 32 ignored. */
    .macro AMO_W id1, id2, op, operand, init, exp_old, exp_new
    la      t0, amo_w
    li      t1, \init
    sd      t1, 0(t0)
    la      t0, amo_w
    li      t2, \operand
    \op     s3, t2, 0(t0)
    CHECK   \id1, \exp_old
    ld      s3, 0(t0)
    CHECK   \id2, \exp_new
    .endm

    .macro AMO_D id1, id2, op, operand, init, exp_old, exp_new
    la      t0, amo_d
    li      t1, \init
    sd      t1, 0(t0)
    la      t0, amo_d
    li      t2, \operand
    \op     s3, t2, 0(t0)
    CHECK   \id1, \exp_old
    ld      s3, 0(t0)
    CHECK   \id2, \exp_new
    .endm

    /* ---- 9 AMO.w operations: init low32=0xFEDCBA98, rs2 low32=0xF ------- */
    AMO_W 130, 131, amoswap.w, 0xDEAD00000000000F, 0x00000000FEDCBA98, 0xFFFFFFFFFEDCBA98, 0x000000000000000F
    AMO_W 132, 133, amoadd.w,  0xDEAD00000000000F, 0x00000000FEDCBA98, 0xFFFFFFFFFEDCBA98, 0x00000000FEDCBAA7
    AMO_W 134, 135, amoxor.w,  0xDEAD00000000000F, 0x00000000FEDCBA98, 0xFFFFFFFFFEDCBA98, 0x00000000FEDCBA97
    AMO_W 136, 137, amoand.w,  0xDEAD00000000000F, 0x00000000FEDCBA98, 0xFFFFFFFFFEDCBA98, 0x0000000000000008
    AMO_W 138, 139, amoor.w,   0xDEAD00000000000F, 0x00000000FEDCBA98, 0xFFFFFFFFFEDCBA98, 0x00000000FEDCBA9F
    AMO_W 140, 141, amomin.w,  0xDEAD00000000000F, 0x00000000FEDCBA98, 0xFFFFFFFFFEDCBA98, 0x00000000FEDCBA98
    AMO_W 142, 143, amomax.w,  0xDEAD00000000000F, 0x00000000FEDCBA98, 0xFFFFFFFFFEDCBA98, 0x000000000000000F
    AMO_W 144, 145, amominu.w, 0xDEAD00000000000F, 0x00000000FEDCBA98, 0xFFFFFFFFFEDCBA98, 0x000000000000000F
    AMO_W 146, 147, amomaxu.w, 0xDEAD00000000000F, 0x00000000FEDCBA98, 0xFFFFFFFFFEDCBA98, 0x00000000FEDCBA98

    /* ---- signed vs unsigned max contrast: INT_MIN vs -1 ------------------ */
    AMO_W 148, 149, amomax.w,  0xFFFFFFFF, 0x0000000080000000, 0xFFFFFFFF80000000, 0x00000000FFFFFFFF
    AMO_W 150, 151, amomaxu.w, 0xFFFFFFFF, 0x0000000080000000, 0xFFFFFFFF80000000, 0x00000000FFFFFFFF

    /* ---- 9 AMO.d operations: init=0x8000000000000001, rs2=0xF ----------- */
    AMO_D 152, 153, amoswap.d, 0x000000000000000F, 0x8000000000000001, 0x8000000000000001, 0x000000000000000F
    AMO_D 154, 155, amoadd.d,  0x000000000000000F, 0x8000000000000001, 0x8000000000000001, 0x8000000000000010
    AMO_D 156, 157, amoxor.d,  0x000000000000000F, 0x8000000000000001, 0x8000000000000001, 0x800000000000000E
    AMO_D 158, 159, amoand.d,  0x000000000000000F, 0x8000000000000001, 0x8000000000000001, 0x0000000000000001
    AMO_D 160, 161, amoor.d,   0x000000000000000F, 0x8000000000000001, 0x8000000000000001, 0x800000000000000F
    AMO_D 162, 163, amomin.d,  0x000000000000000F, 0x8000000000000001, 0x8000000000000001, 0x8000000000000001
    AMO_D 164, 165, amomax.d,  0x000000000000000F, 0x8000000000000001, 0x8000000000000001, 0x000000000000000F
    AMO_D 166, 167, amominu.d, 0x000000000000000F, 0x8000000000000001, 0x8000000000000001, 0x000000000000000F
    AMO_D 168, 169, amomaxu.d, 0x000000000000000F, 0x8000000000000001, 0x8000000000000001, 0x8000000000000001

    /* ---- signed vs unsigned 64-bit max contrast -------------------------- */
    AMO_D 170, 171, amomax.d,  0xFFFFFFFFFFFFFFFF, 0x8000000000000000, 0x8000000000000000, 0xFFFFFFFFFFFFFFFF
    AMO_D 172, 173, amomaxu.d, 0xFFFFFFFFFFFFFFFF, 0x8000000000000000, 0x8000000000000000, 0xFFFFFFFFFFFFFFFF

    /* ---- LR.W / SC.W success, reservation consumption --------------------
     * CHECK writes to the signature block (sd) and would clear a live
     * reservation, so LR and SC are back-to-back; t5/t6 hold results across
     * CHECK (CHECK clobbers only t1..t4). */
    la      t0, amo_sc_mem
    li      t1, 0x1122334455667788
    sd      t1, 0(t0)
    li      t2, 0xAABBCCDD
    lr.w    t6, 0(t0)                 /* t6 = 0x55667788, reservation set */
    sc.w    s3, t2, 0(t0)             /* immediate next instruction */
    mv      t5, s3                    /* save SC status (0) */
    mv      s3, t6
    CHECK   174, 0x55667788
    mv      s3, t5
    CHECK   175, 0                    /* reservation valid & addr matches */
    ld      s3, 0(t0)
    CHECK   176, 0x11223344AABBCCDD   /* low word updated, high word kept */
    sc.w    s3, t2, 0(t0)
    CHECK   177, 1                    /* sc itself consumes reservation */
    ld      s3, 0(t0)
    CHECK   178, 0x11223344AABBCCDD

    /* ---- SC.W address mismatch failure ----------------------------------- */
    la      t0, amo_sc_mem
    li      t2, 0xCAFEBABE
    addi    t1, t0, 8
    lr.w    t6, 0(t0)
    sc.w    s3, t2, 0(t1)
    CHECK   179, 1                    /* addr != res_addr -> fail */
    ld      s3, 8(t0)
    CHECK   180, 0x1357246855667788   /* target memory untouched */

    /* ---- reservation invalidated by another store ------------------------ */
    la      t0, amo_sc_mem
    lr.w    t6, 0(t0)
    li      t4, 0x12345678
    sd      t4, 0(t0)                 /* clears reservation */
    li      t2, 0xAABBCCDD
    sc.w    s3, t2, 0(t0)
    CHECK   181, 1
    ld      s3, 0(t0)
    CHECK   182, 0x0000000012345678   /* sc did not overwrite the store */

    /* ---- reservation invalidated by an AMO ------------------------------- */
    la      t0, amo_sc_mem
    lr.w    t6, 0(t0)
    li      t2, 0xAABBCCDD
    amoswap.w t6, t2, 0(t0)           /* clears reservation */
    sc.w    s3, t2, 0(t0)
    CHECK   183, 1

    /* ---- LR.D / SC.D success and size mismatch --------------------------- */
    la      t0, amo_sc_mem
    li      t1, 0x1122334455667788
    sd      t1, 0(t0)
    li      t2, 0x0102030405060708
    lr.d    t6, 0(t0)
    sc.d    s3, t2, 0(t0)
    mv      t5, s3
    mv      s3, t6
    CHECK   184, 0x1122334455667788
    mv      s3, t5
    CHECK   185, 0
    ld      s3, 0(t0)
    CHECK   186, 0x0102030405060708
    la      t0, amo_sc_mem
    li      t2, 0xDEADBEEF
    lr.d    t6, 0(t0)
    sc.w    s3, t2, 0(t0)
    CHECK   187, 1                    /* .d reservation vs .w sc -> fail */
    ld      s3, 0(t0)
    CHECK   188, 0x0102030405060708

    /* ---- LR.W sign extension of negative 32-bit word --------------------- */
    la      t0, amo_sc_mem
    li      t1, 0x0000000080000001
    sd      t1, 0(t0)
    lr.w    s3, 0(t0)
    CHECK   189, 0xFFFFFFFF80000001

    /* ---- aq/rl ordering-bit encodings accepted as single-hart in-order ---- */
    li      t2, 0x0000000000000005
    amoswap.w.aqrl s3, t2, 0(t0)
    CHECK   190, 0xFFFFFFFF80000001   /* aqrl .w still returns sign-ext old */
    ld      s3, 0(t0)
    CHECK   191, 5
    li      t2, 0x0000000000000009
    lr.w.aq t6, 0(t0)
    sc.w.rl s3, t2, 0(t0)
    mv      t5, s3
    mv      s3, t6
    CHECK   192, 5
    mv      s3, t5
    CHECK   193, 0
    la      t0, amo_sc_mem
    li      t2, 0x0000000000000001
    amoadd.d.rl s3, t2, 0(t0)
    CHECK   194, 9
    ld      s3, 0(t0)
    CHECK   195, 10


    /* =======================================================================
     * RM5: RV64C directed cases T196..T227 (.option rvc)
     * Deliberately mixes 16-bit and 32-bit instructions so that PC%4==2 and
     * cross-32-bit / cross-64-bit boundary fetches are exercised continuously.
     * sp is set to a scratch area (0x8000F000, disjoint from the signature
     * block at 0x80010000) for the stack-relative C instructions.
     * ======================================================================= */
    .option rvc
    .macro LI64 reg, val
    .option norvc
    li      \reg, \val
    .option rvc
    .endm

    .macro CCHECK id, exp
    .option norvc
    li      t1, 40 + (\id)*32
    add     t1, s0, t1
    li      t2, \id
    sd      t2, 0(t1)
    li      t3, \exp
    sd      s3, 16(t1)
    sd      t3, 24(t1)
    beq     s3, t3, .Lc_pass_\id
    sd      zero, 8(t1)
    addi    s2, s2, 1
    j       .Lc_end_\id
.Lc_pass_\id:
    li      t4, 1
    sd      t4, 8(t1)
    addi    s1, s1, 1
.Lc_end_\id:
    .option rvc
    .endm

c.nop                                   /* 2-byte pad: shifts following 32-bit code to PC%4==2 */
    .option norvc
    LI64      sp, 0x8000F000        /* 64-bit li: avoid c.addiw clearing upper 32 bits */
    .option rvc

    /* ---- Q1: C.LI / C.ADDI (6-bit sign extension) ---- */
    c.li    t0, -1
    c.addi  t0, -1
    mv      s3, t0
    CCHECK  196, 0xFFFFFFFFFFFFFFFE

    /* ---- Q1: C.ADDIW (32-bit wrap + sign extension to 64) ---- */
    li      t0, 0x7FFFFFFF
    c.addiw t0, 1
    mv      s3, t0
    CCHECK  197, 0xFFFFFFFF80000000

    /* ---- Q1: C.LUI (6-bit signed << 12) ---- */
    c.lui   t0, 0x1f
    mv      s3, t0
    CCHECK  198, 0x1F000

    /* ---- Q1: C.ADDI16SP (10-bit signed) ---- */
    c.addi16sp sp, -512
    mv      s3, sp
    CCHECK  199, 0x8000EE00

    /* ---- Q0: C.ADDI4SPN ---- */
    c.addi4spn a0, sp, 8
    mv      s3, a0
    CCHECK  200, 0x8000EE08

    /* ---- Q1: C.SRLI / C.SRAI / C.ANDI ---- */
    li      a0, -1
    c.srli  a0, 63
    mv      s3, a0
    CCHECK  201, 1

    LI64      a0, 0x8000000000000000
    c.srai  a0, 60
    mv      s3, a0
    CCHECK  202, 0xFFFFFFFFFFFFFFF8

    li      a0, -1
    c.andi  a0, -5
    mv      s3, a0
    CCHECK  203, 0xFFFFFFFFFFFFFFFB

    /* ---- Q1 CA-type: C.SUB / C.XOR / C.OR / C.AND ---- */
    li      a0, 10
    li      a1, 3
    c.sub   a0, a1                    /* rd' = rd' - rs2' = 10 - 3 */
    mv      s3, a0
    CCHECK  204, 7

    li      a0, 0xAA
    li      a1, 0x0F
    c.xor   a0, a1
    mv      s3, a0
    CCHECK  205, 0xA5

    li      a0, 0xAA
    li      a1, 0x55
    c.or    a0, a1
    mv      s3, a0
    CCHECK  206, 0xFF

    li      a0, 0xAA
    li      a1, 0x0F
    c.and   a0, a1
    mv      s3, a0
    CCHECK  207, 0x0A

    /* ---- Q2: C.SLLI (6-bit shamt) ---- */
    li      a0, 1
    c.slli  a0, 40
    mv      s3, a0
    CCHECK  208, 0x10000000000

    /* ---- Q2: C.MV / C.ADD ---- */
    li      a1, 0x1234
    c.mv    a0, a1
    li      a1, 5
    c.add   a0, a1
    mv      s3, a0
    CCHECK  209, 0x1239

    /* ---- Q2: C.J forward (skips an explicit 32-bit lui) ---- */
    li      a0, 1
    c.j     .Lc_j_done
    lui     a0, 0x12345                /* 32-bit instruction, must be skipped */
.Lc_j_done:
    mv      s3, a0
    CCHECK  210, 1

    /* ---- Q2: C.BEQZ / C.BNEZ ---- */
    li      a0, 0
    c.beqz  a0, .Lbeqz_taken
    li      s3, 99
    j       .Lbeqz_done
.Lbeqz_taken:
    li      s3, 7
.Lbeqz_done:
    CCHECK  211, 7

    li      a0, 5
    c.bnez  a0, .Lbnez_taken
    li      s3, 99
    j       .Lbnez_done
.Lbnez_taken:
    li      s3, 8
.Lbnez_done:
    CCHECK  212, 8

    /* ---- Q2: C.SWSP / C.LWSP (zero-extended word) ---- */
    .option norvc
    LI64      sp, 0x8000F000
    .option rvc
    LI64      a0, 0x1122334455667788
    c.swsp  a0, 4(sp)
    li      a0, 0
    c.lwsp  a0, 4(sp)
    mv      s3, a0
    CCHECK  213, 0x55667788

    /* ---- Q2: C.LWSP sign extension ---- */
    LI64      a0, 0x80000000
    c.swsp  a0, 8(sp)
    li      a0, 0
    c.lwsp  a0, 8(sp)
    mv      s3, a0
    CCHECK  214, 0xFFFFFFFF80000000

    /* ---- Q2: C.SDSP / C.LDSP ---- */
    LI64      a0, 0xDEADBEEFCAFEBABE
    c.sdsp  a0, 16(sp)
    li      a0, 0
    c.ldsp  a0, 16(sp)
    mv      s3, a0
    CCHECK  215, 0xDEADBEEFCAFEBABE

    /* ---- Q0: C.LD at maximum 248-byte offset (rs1' = a1 = x11) ---- */
    LI64      a0, 0x0102030405060708
    c.sdsp  a0, 0(sp)
    addi    a1, sp, 0
    c.ld    a0, 0(a1)
    mv      s3, a0
    CCHECK  216, 0x0102030405060708

    /* ---- Q0: C.LW at 124-byte offset ---- */
    li      a2, 0x76543210
    c.swsp  a2, 124(sp)
    addi    a1, sp, 0
    c.lw    a0, 124(a1)
    mv      s3, a0
    CCHECK  217, 0x76543210

    /* ---- Q0: C.SW at 120-byte offset ---- */
    li      a2, 0x13572468
    addi    a1, sp, 0
    c.sw    a2, 120(a1)
    c.lwsp  a0, 120(sp)
    mv      s3, a0
    CCHECK  218, 0x13572468

    /* ---- Q0: C.SD at 248-byte offset ---- */
    LI64      a2, 0x0011223344556677
    addi    a1, sp, 0
    c.sd    a2, 248(a1)
    c.ldsp  a0, 248(sp)
    mv      s3, a0
    CCHECK  219, 0x0011223344556677

    /* ---- Q2: C.JR clears target bit 0 ---- */
    la      a0, .Lc_jr_target
    ori     a0, a0, 1
    c.jr    a0
    li      s3, 99
.Lc_jr_target:
    li      s3, 42
    CCHECK  220, 42

    /* ---- Q2: C.JALR link = PC + 2 and clears target bit 0 ---- */
    la      a0, .Lc_jalr_target
    ori     a0, a0, 1
    c.jalr  a0
.Lc_jalr_next:
    li      s3, 99
.Lc_jalr_target:
    la      t0, .Lc_jalr_next
    sub     s3, ra, t0
    CCHECK  221, 0

    /* ---- Q2: C.EBREAK -> cause=3, mepc = 16-bit PC, step by 2 ---- */
    ld      t1, 56(s5)
    sd      t1, 72(s5)
    la      t0, .Lc_ebreak_site
    sd      t0, 64(s5)
.Lc_ebreak_site:
    c.ebreak
    ld      s3, 24(s5)
    CCHECK  222, 3
    ld      s3, 40(s5)
    CCHECK  223, 0
    la      t0, .Lc_ebreak_site
    ld      s3, 32(s5)
    sub     s3, s3, t0
    CCHECK  224, 0
    ld      s3, 56(s5)
    ld      t1, 72(s5)
    sub     s3, s3, t1
    CCHECK  225, 1

    /* ---- Reserved 16-bit encoding -> cause=2, mtval = zero-ext halfword ---- */
.Lc_bad:
    .short  0x6001                    /* Q0 funct3=011: reserved */
    ld      s3, 24(s5)
    CCHECK  226, 2
    ld      s3, 40(s5)
    CCHECK  227, 0x6001

    /* ---- Signature header + finisher -------------------------------------- */
    .option norvc
    li      t0, 0x524D355350524F42
    sd      t0, 0(s0)
    li      t0, 227
    sd      t0, 8(s0)
    sd      s1, 16(s0)
    sd      s2, 24(s0)
    li      t0, 0x444F4E45
    sd      t0, 32(s0)

    li      t0, 0x00015555
    bnez    s2, rm3_finisher
    li      t0, 0x00425555
rm3_finisher:
    li      t1, 0x00100000
    sd      t0, 0(t1)
1:  j       1b

rm3_finisher_fail:
rm1_finisher_fail:
    li      t0, 0x00023333
    li      t1, 0x00100000
    sd      t0, 0(t1)
1:  j       1b

    /* ---- Trap handler ----------------------------------------------------
     * ctx layout (s5 = ctx base, swapped with mscratch on entry):
     *   +0  saved t5     +8  saved t6     +16 saved s5
     *   +24 mcause       +32 mepc         +40 mtval
     *   +48 mstatus      +56 trap_count   +64 scratch for expected mtval
     * ------------------------------------------------------------------- */
    .p2align 2
.Ltrap_handler:
    csrrw   s5, mscratch, s5          /* s5 <- ctx ptr, mscratch <- old s5 */
    sd      t5, 0(s5)
    sd      t6, 8(s5)
    csrr    t5, mscratch
    sd      t5, 16(s5)
    csrr    t6, mcause
    sd      t6, 24(s5)
    csrr    t6, mepc
    sd      t6, 32(s5)
    csrr    t6, mtval
    sd      t6, 40(s5)
    csrr    t6, mstatus
    sd      t6, 48(s5)
    ld      t6, 56(s5)
    addi    t6, t6, 1
    sd      t6, 56(s5)
    ld      t6, 24(s5)                /* interrupt if mcause[63]==1 */
    srai    t6, t6, 63
    bnez    t6, .Ltrap_is_int
    csrr    t6, mepc                  /* synchronous: step mepc by instruction length */
    lhu     t5, 0(t6)                 /* IALIGN=16: halfword at mepc */
    andi    t5, t5, 3
    xori    t5, t5, 3                 /* zero iff 32-bit instruction */
    beqz    t5, .Ltrap_step4
    addi    t6, t6, 2                 /* 16-bit compressed instruction */
    j       .Ltrap_mepc_done
.Ltrap_step4:
    addi    t6, t6, 4
.Ltrap_mepc_done:
    csrrw   zero, mepc, t6            /* ctx+32 keeps raw mepc at trap */
    j       .Ltrap_restore
.Ltrap_is_int:
    li      t6, 0x80                  /* software ack of injected MTIP */
    csrrc   zero, mip, t6
.Ltrap_restore:
    ld      t5, 0(s5)
    ld      t6, 8(s5)
    csrrw   s5, mscratch, s5          /* restore s5, mscratch <- ctx ptr */
    mret

    .section .rodata
    .balign 8
dat:
    .dword 0
trap_ctx:
    .zero 96
    .balign 8
amo_w:
    .dword 0x00000000FEDCBA98
amo_d:
    .dword 0x8000000000000001
    .balign 8
amo_sc_mem:
    .dword 0x1122334455667788
amo_sc_other:
    .dword 0x1357246855667788
