#include <cstdint>
#include <iostream>

std::uint64_t mod0_value(std::uint64_t seed);
std::uint64_t mod1_value(std::uint64_t seed);
std::uint64_t mod2_value(std::uint64_t seed);
std::uint64_t mod3_value(std::uint64_t seed);
std::uint64_t mod4_value(std::uint64_t seed);
std::uint64_t mod5_value(std::uint64_t seed);
std::uint64_t mod6_value(std::uint64_t seed);
std::uint64_t mod7_value(std::uint64_t seed);

int main() {
    std::uint64_t sum = 0;
    for (std::uint64_t seed = 1; seed <= 256; ++seed) {
        sum += mod0_value(seed) + mod1_value(seed) + mod2_value(seed)
             + mod3_value(seed) + mod4_value(seed) + mod5_value(seed)
             + mod6_value(seed) + mod7_value(seed);
    }
    std::cout << "lc046 checksum=" << sum << '\n';
    return 0;
}
