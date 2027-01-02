/* RM0 probe linker script: load-and-run at 0x80000000 (VMA == LMA). */
ENTRY(_start)

SECTIONS
{
  . = 0x80000000;

  .text :
  {
    _text_start = .;
    *(.text.init)
    *(.text*)
    _text_end = .;
  }

  . = ALIGN(8);
  .data :
  {
    *(.data*)
    *(.rodata*)
    *(.sdata*)
  }

  . = ALIGN(8);
  _end = .;
}
