#include <algorithm>
#include <chrono>
#include <cstdint>
#include <cstdlib>
#include <iostream>
#include <string>
#include <string_view>
#include <vector>

#include <unistd.h>

#if defined(__GNUC__) || defined(__clang__)
#define NOINLINE __attribute__((noinline, noclone))
#else
#define NOINLINE
#endif

constexpr std::uint32_t kThreshold = 128;

NOINLINE std::int64_t sum_if(const std::uint32_t* values, std::size_t count) {
    std::int64_t sum = 0;
    for (std::size_t i = 0; i < count; ++i) {
        const std::int64_t value = values[i];
        if (values[i] < kThreshold) {
            sum += value;
        } else {
            sum -= value;
        }
    }
    return sum;
}

NOINLINE std::int64_t sum_branchless(const std::uint32_t* values, std::size_t count) {
    std::int64_t sum = 0;
    for (std::size_t i = 0; i < count; ++i) {
        const std::int64_t value = values[i];
        // mask = 0 when value < 128 and -1 otherwise.
        // (value ^ mask) - mask is value for mask=0 and -value for mask=-1.
        const std::int64_t mask = -static_cast<std::int64_t>(values[i] >= kThreshold);
        sum += (value ^ mask) - mask;
    }
    return sum;
}

std::vector<std::uint32_t> make_input(std::string_view pattern, std::size_t count) {
    std::vector<std::uint32_t> values(count);
    if (pattern == "all-true") {
        std::fill(values.begin(), values.end(), 64);
        return values;
    }
    if (pattern == "sorted") {
        for (std::size_t i = 0; i < count; ++i) {
            values[i] = static_cast<std::uint32_t>((i * 256ULL) / count);
        }
        return values;
    }

    // SplitMix64: deterministic input, independent of the measured code.
    std::uint64_t state = 0x9e3779b97f4a7c15ULL;
    for (std::size_t i = 0; i < count; ++i) {
        state += 0x9e3779b97f4a7c15ULL;
        std::uint64_t z = state;
        z = (z ^ (z >> 30)) * 0xbf58476d1ce4e5b9ULL;
        z = (z ^ (z >> 27)) * 0x94d049bb133111ebULL;
        z ^= z >> 31;
        values[i] = static_cast<std::uint32_t>((z >> 32) & 0xffU);
    }
    return values;
}

int main(int argc, char** argv) {
    if (argc != 4) {
        std::cerr << "usage: bench <if|branchless> <random|sorted|all-true> <count>\n";
        return 2;
    }
    const std::string_view implementation = argv[1];
    const std::string_view pattern = argv[2];
    const std::size_t count = static_cast<std::size_t>(std::strtoull(argv[3], nullptr, 10));
    if (count == 0 || (implementation != "if" && implementation != "branchless")) {
        return 2;
    }

    auto values = make_input(pattern, count);
    const auto kernel = implementation == "if" ? sum_if : sum_branchless;
    const std::int64_t warmup_checksum = kernel(values.data(), values.size());
    if (warmup_checksum == 0x7fffffffffffffffLL) {
        std::cerr << "unreachable\n";
    }

    // The Python driver attaches perf only after this line.
    std::cout << "READY " << static_cast<long>(getpid()) << std::endl;
    std::string go;
    if (!std::getline(std::cin, go) || go != "run") {
        return 3;
    }

    const auto start = std::chrono::steady_clock::now();
    const std::int64_t checksum = kernel(values.data(), values.size());
    const auto end = std::chrono::steady_clock::now();
    const auto elapsed_ns = std::chrono::duration_cast<std::chrono::nanoseconds>(end - start).count();
    std::cout << "RESULT " << implementation << ' ' << pattern << ' ' << count << ' '
              << elapsed_ns << ' ' << checksum << std::endl;
    return 0;
}
