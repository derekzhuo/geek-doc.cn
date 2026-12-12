#ifndef DPI_BANK2_HH
#define DPI_BANK2_HH

// Imported by the RTL ALU (opcode 7 saturation path).
extern "C" int dpi_bank2_clip(int a, int lim);

int dpi_bank2_format_len(int x);

#endif  // DPI_BANK2_HH
