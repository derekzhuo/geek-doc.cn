/* Teaching counter-example: VMA (execution address) and LMA (load address) separated. */
ENTRY(_start)

SECTIONS
{
  .text VMA_BASE : AT(LMA_BASE)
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
