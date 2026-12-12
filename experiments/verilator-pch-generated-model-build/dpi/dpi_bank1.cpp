// Bank 1: random distributions, reached from the RTL ALU.
#include "dpi_bank1.hh"
#include "dpi_common.hh"

#include <random>
#include <vector>

extern "C" int dpi_bank1_rot(int a) {
    unsigned u = static_cast<unsigned>(a);
    return static_cast<int>((u << 7) | (u >> 25));
}

int dpi_bank1_jitter(int seed) {
    std::mt19937 gen(static_cast<unsigned>(seed));
    std::normal_distribution<double> dist(0.0, 16.0);
    std::vector<double> samples(32);
    for (double& s : samples) s = dist(gen);
    double acc = 0.0;
    for (double s : samples) acc += s;
    return static_cast<int>(acc / static_cast<double>(samples.size()));
}
