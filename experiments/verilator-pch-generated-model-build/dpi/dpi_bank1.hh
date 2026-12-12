#ifndef DPI_BANK1_HH
#define DPI_BANK1_HH

// Imported by the RTL ALU (opcode 6 path).
extern "C" int dpi_bank1_rot(int a);

int dpi_bank1_jitter(int seed);

#endif  // DPI_BANK1_HH
