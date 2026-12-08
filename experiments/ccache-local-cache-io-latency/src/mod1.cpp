#include "calc.hpp"

std::uint64_t mod1_value(std::uint64_t seed) {
    std::uint64_t acc = 0;
    for (std::uint64_t i = 0; i < 4096; ++i) {
        acc += mix64(seed + i * 7 + 11);
    }
    return acc;
}
