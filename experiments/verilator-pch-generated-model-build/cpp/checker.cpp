#include "checker.hpp"
#include "dpi_bank3.hh"
#include "dpi_bank4.hh"
#include "dpi_bank5.hh"

#include <vector>

std::int64_t checker_step(std::int64_t acc, int round) {
    acc ^= (static_cast<std::int64_t>(round) * 0x100000001B3LL);
    acc += (round & 0x3F);
    return acc;
}

std::int64_t checker_dpi_selftest() {
    std::vector<int> vals(24);
    for (int i = 0; i < 24; ++i) vals[i] = (i * 37) ^ 0x5A;
    std::int64_t acc = static_cast<std::int64_t>(dpi_bank4_fold(vals.data(), 24));
    acc ^= static_cast<std::int64_t>(dpi_bank3_digest(0xABCDEF, 8));
    acc ^= static_cast<std::int64_t>(dpi_bank5_pick(0x20261210u));
    return acc;
}
