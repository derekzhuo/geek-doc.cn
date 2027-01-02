/*
 * gs006 start: minimal stack setup, then call main().
 */

    .section .text.init
    .globl _start
_start:
    /* stack at the top of the 128 MiB RAM (0x80000000 + 0x8000000) */
    li      sp, 0x87fffff0
    call    main
1:  wfi
    j       1b
