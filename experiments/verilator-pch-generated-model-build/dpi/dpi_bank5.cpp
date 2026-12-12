// Bank 5: bitset / bernoulli workload, called only from the C++ testbench.
#include "dpi_bank5.hh"
#include "dpi_common.hh"

#include <bitset>
#include <random>

std::uint32_t dpi_bank5_pick(std::uint32_t seed) {
    std::mt19937 gen(seed);
    std::bernoulli_distribution coin(0.5);
    std::bitset<64> mask;
    for (std::size_t i = 0; i < mask.size(); ++i) {
        if (coin(gen)) mask.set(i);
    }
    return static_cast<std::uint32_t>(mask.to_ullong())
         ^ static_cast<std::uint32_t>(dpi_common_fold(seed, 7));
}
