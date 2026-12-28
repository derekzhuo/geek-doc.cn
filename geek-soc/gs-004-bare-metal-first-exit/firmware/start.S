/* GS-004: minimal RV64 bare-metal image that exits via sifive_test finisher. */
.section .text.init
.globl _start
.type _start, @function
_start:
    /* Leave a qtest-readable trace in RAM before requesting shutdown. */
    li      t0, 0x80010000
    li      t1, 0x004B4F3430305347
    sd      t1, 0(t0)
    li      t1, EXIT_CODE
    sd      t1, 8(t0)
    li      t1, FINISH_STATUS
    sd      t1, 16(t0)

    /* Short settle loop so qtest can observe the RAM marker before shutdown. */
    li      t2, SETTLE_ITERS
1:  addi    t2, t2, -1
    bnez    t2, 1b

    /* SiFive Test Finisher: (code << 16) | status; FINISHER_PASS=0x5555. */
    li      t0, 0x100000
    li      t1, FINISHER_WORD
    sw      t1, 0(t0)

2:  j       2b
.size _start, . - _start
