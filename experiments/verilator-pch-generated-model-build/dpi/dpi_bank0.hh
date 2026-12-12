#ifndef DPI_BANK0_HH
#define DPI_BANK0_HH

// Imported by the RTL ALU (opcode 7 path).
extern "C" int dpi_bank0_mix(int a, int b);

// Runtime-side helper, called from the C++ testbench.
unsigned dpi_bank0_classify(int x);

#endif  // DPI_BANK0_HH
