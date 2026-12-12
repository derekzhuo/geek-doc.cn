#ifndef CHECKER_HPP
#define CHECKER_HPP

#include <cstdint>

// Defined in checker.cpp.
std::int64_t checker_step(std::int64_t acc, int round);

// One-shot self test of the DPI banks not referenced from RTL.
std::int64_t checker_dpi_selftest();

#endif  // CHECKER_HPP
