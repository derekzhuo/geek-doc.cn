ENTRY(_start)

SECTIONS
{
    . = firmware_start;

    .text : {
        *(.text.init)
        *(.text)
    }

    . = ALIGN(8);
    .rodata : { *(.rodata*) }
    .data : { *(.data*) }
    .bss : { *(.bss*) *(COMMON) }

    /DISCARD/ : {
        *(.comment)
        *(.note*)
        *(.eh_frame*)
    }
}
