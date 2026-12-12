// Bank 3: valarray / complex workload, called only from the C++ testbench.
#include "dpi_bank3.hh"
#include "dpi_common.hh"

#include <complex>
#include <valarray>

std::uint64_t dpi_bank3_digest(std::uint64_t seed, int rounds) {
    std::valarray<std::complex<double>> wave(64);
    for (std::size_t i = 0; i < wave.size(); ++i) {
        wave[i] = std::complex<double>(static_cast<double>(i),
                                       static_cast<double>(seed & 0xFF));
    }
    std::uint64_t acc = seed ^ DpiBlend<3, 17, 42, 99>::value;
    for (int r = 0; r < rounds; ++r) {
        wave = std::sqrt(wave * wave + std::complex<double>(1.0, 0.0));
        acc = dpi_common_fold(acc, static_cast<unsigned>(wave[r % 64].real()));
    }
    return acc;
}
