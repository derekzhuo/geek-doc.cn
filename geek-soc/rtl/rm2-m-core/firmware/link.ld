ENTRY(_start)
MEMORY
{
  ram (rwx) : ORIGIN = 0x80000000, LENGTH = 128K
}
SECTIONS
{
  . = 0x80000000;
  .text : { *(.text*) }
  . = 0x80011000;
  .rodata : { *(.rodata*) }
  .data : { *(.data*) }
  .bss : { *(.bss*) }
}
