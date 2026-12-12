#ifndef DPI_BANK3_HH
#define DPI_BANK3_HH

#include <cstdint>

// Not referenced from RTL; exercised by the C++ testbench so the object is
// still part of every link.
std::uint64_t dpi_bank3_digest(std::uint64_t seed, int rounds);

#endif  // DPI_BANK3_HH
