/* GS-004 minimal bare-metal linker script: VMA vs LMA are explicit symbols. */
ENTRY(_start)

SECTIONS
{
  . = VMA_BASE;

  .text : AT(LMA_BASE)
  {
    _text_start = .;
    *(.text.init)
    *(.text*)
    *(.rodata*)
    _text_end = .;
  }

  . = ALIGN(8);
  _end = .;
}
