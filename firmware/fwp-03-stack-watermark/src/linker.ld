ENTRY(Reset_Handler)

MEMORY
{
    FLASH (rx)  : ORIGIN = 0x00000000, LENGTH = 256K
    RAM   (rwx) : ORIGIN = 0x20000000, LENGTH = 64K
}

SECTIONS
{
    .text : {
        KEEP(*(.vectors))
        *(.text*)
        *(.rodata*)
    } > FLASH

    .data : {
        . = ALIGN(4);
        _sdata = .;
        *(.data*)
        _edata = .;
    } > RAM AT > FLASH
    _sidata = LOADADDR(.data);

    .bss : {
        . = ALIGN(4);
        _sbss = .;
        *(.bss*)
        *(COMMON)
        _ebss = .;
    } > RAM

    .guard (NOLOAD) : {
        . = ALIGN(8);
        _guard_start = .;
        KEEP(*(.stack_guard))
        _guard_end = .;
    } > RAM

    .stack (NOLOAD) : {
        . = ALIGN(8);
        _stack_start = .;
        . = . + 4096;
        . = ALIGN(8);
        _stack_end = .;
    } > RAM

    ASSERT(_guard_end <= _stack_start, "guard and stack overlap unexpectedly")
    ASSERT(_stack_end <= ORIGIN(RAM) + LENGTH(RAM), "RAM overflowed")

    /DISCARD/ : {
        *(.comment)
        *(.ARM.attributes)
    }
}
