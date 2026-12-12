// Bank 4: ordered map / set workload, called only from the C++ testbench.
#include "dpi_bank4.hh"
#include "dpi_common.hh"

#include <map>
#include <set>

std::uint64_t dpi_bank4_fold(const int* vals, unsigned n) {
    std::map<int, int> ranked;
    std::set<int> unique;
    for (unsigned i = 0; i < n; ++i) {
        ranked[vals[i]] += 1;
        unique.insert(vals[i]);
    }
    std::uint64_t acc = DpiBlend<4, 8, 15, 16, 23>::value;
    for (const auto& kv : ranked) {
        acc = dpi_common_fold(acc,
                              static_cast<unsigned>(kv.first) * 17u + kv.second);
    }
    for (int v : unique) acc ^= static_cast<unsigned>(v) + 0x9E3779B9u;
    return acc;
}
