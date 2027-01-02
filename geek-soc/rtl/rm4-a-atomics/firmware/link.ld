ENTRY(_start)
MEMORY
{
  ram (rwx) : ORIGIN = 0x80000000, LENGTH = 128K
}
SECTIONS
{
  . = 0x80000000;
  .text : { *(.text*) }
  /* 195 tests * 32B + 40B header = 0x1868 bytes at 0x80010000; keep rodata clear. */
  . = 0x8001C000;
  .rodata : { *(.rodata*) }
  .data : { *(.data*) }
  .bss : { *(.bss*) }
}
