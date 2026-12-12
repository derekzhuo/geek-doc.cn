// Bank 0: regex + unordered_map workload, reached from the RTL ALU.
#include "dpi_bank0.hh"
#include "dpi_common.hh"

#include <regex>
#include <sstream>
#include <unordered_map>

extern "C" int dpi_bank0_mix(int a, int b) {
    std::unordered_map<int, int> table;
    table.reserve(16);
    for (int i = 0; i < 16; ++i) {
        table.emplace(i, dpi_common_fold(0, static_cast<unsigned>(i)) & 0xFFFF);
    }
    std::ostringstream oss;
    oss << "mix-" << a << "-" << b;
    static const std::regex token(R"([0-9]+)");
    int hits = 0;
    const std::string rendered = oss.str();
    for (auto it = std::sregex_iterator(rendered.begin(), rendered.end(), token);
         it != std::sregex_iterator(); ++it) {
        // Full 32-bit values can render ten-digit groups that exceed int
        // range, so accumulate through long long and fold the low bits.
        hits += static_cast<int>(std::stoll((*it).str()) & 0xFFFF);
    }
    int v = (a ^ b) + hits + table[a & 0xF];
    return static_cast<int>(dpi_common_fold(static_cast<unsigned long long>(v),
                                            static_cast<unsigned>(b)));
}

unsigned dpi_bank0_classify(int x) {
    static const std::regex even(R"(^\d*[02468]$)");
    std::ostringstream oss;
    oss << static_cast<unsigned>(x);
    return std::regex_match(oss.str(), even) ? 2u : 1u;
}
