ENTRY(_start)
MEMORY
{
  ram (rwx) : ORIGIN = 0x80000000, LENGTH = 128K
}
SECTIONS
{
  . = 0x80000000;
  .text : { *(.text*) }
  /* 128 tests * 32B + 40B header = 0x8028 bytes; keep rodata clear of it. */
  . = 0x8001C000;
  .rodata : { *(.rodata*) }
  .data : { *(.data*) }
  .bss : { *(.bss*) }
}
