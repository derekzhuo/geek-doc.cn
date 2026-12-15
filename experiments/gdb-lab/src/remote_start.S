.section .text.start, "ax", @progbits
.globl _start
.type _start, @function
_start:
    la sp, _stack_top
    call remote_main
1:
    wfi
    j 1b
.size _start, . - _start
