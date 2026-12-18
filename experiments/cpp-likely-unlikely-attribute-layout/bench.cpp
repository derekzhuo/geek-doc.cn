#include <chrono>
#include <cstdint>
#include <cstdio>
#include <cstdlib>
#include <iostream>
#include <string>
#include <vector>
#include <unistd.h>

#ifndef HINT_MODE
#define HINT_MODE 0
#endif

#if HINT_MODE == 1
#define TRUE_HINT [[likely]]
#define FALSE_HINT
#elif HINT_MODE == 2
#define TRUE_HINT [[unlikely]]
#define FALSE_HINT
#elif HINT_MODE == 3
#define TRUE_HINT
#define FALSE_HINT [[unlikely]]
#else
#define TRUE_HINT
#define FALSE_HINT
#endif

#define NOINLINE __attribute__((noinline, noclone))

#define COLD_STEP(K)                                                        \
    do {                                                                    \
        acc ^= (acc >> 13) + static_cast<std::int64_t>(value) * ((K) + 3); \
        acc *= 3;                                                           \
        acc += static_cast<std::int64_t>(K) * 0x9e3779b97f4a7c15LL;       \
    } while (0)
#define COLD_4(K) COLD_STEP(K); COLD_STEP((K) + 1); COLD_STEP((K) + 2); COLD_STEP((K) + 3)
#define COLD_8(K) COLD_4(K); COLD_4((K) + 4)
#define COLD_24 COLD_8(0); COLD_8(8); COLD_8(16)

NOINLINE std::int64_t run_pass(
    const std::uint32_t* values, std::size_t count, std::uint32_t threshold) {
    std::int64_t acc = 0;
    for (std::size_t i = 0; i < count; ++i) {
        const std::uint32_t value = values[i];
        if (value < threshold) TRUE_HINT {
            acc += static_cast<std::int64_t>(value & 0xff) + (acc >> 63);
        } else FALSE_HINT {
            COLD_24;
        }
    }
    return acc;
}

static std::uint64_t splitmix64(std::uint64_t& state) {
    std::uint64_t z = (state += 0x9e3779b97f4a7c15ULL);
    z = (z ^ (z >> 30)) * 0xbf58476d1ce4e5b9ULL;
    z = (z ^ (z >> 27)) * 0x94d049bb133111ebULL;
    return z ^ (z >> 31);
}

int main(int argc, char** argv) {
    if (argc != 3) {
        std::cerr << "usage: bench <hit-percent 50|90|99> <count>\n";
        return 2;
    }
    const std::uint32_t hit = static_cast<std::uint32_t>(std::stoul(argv[1]));
    const std::size_t count = static_cast<std::size_t>(std::stoull(argv[2]));
    const std::uint32_t threshold = hit * 10;

    std::vector<std::uint32_t> values(count);
    std::uint64_t state = 0x243f6a8885a308d3ULL;
    for (auto& value : values) value = static_cast<std::uint32_t>(splitmix64(state) % 1000);

    volatile std::int64_t warmup = run_pass(values.data(), count, threshold);
    (void)warmup;
    std::cout << "READY " << static_cast<long>(getpid()) << std::endl;

    std::string command;
    while (std::getline(std::cin, command)) {
        if (command == "run") {
            const auto start = std::chrono::steady_clock::now();
            const std::int64_t checksum = run_pass(values.data(), count, threshold);
            const auto finish = std::chrono::steady_clock::now();
            const auto elapsed_ns =
                std::chrono::duration_cast<std::chrono::nanoseconds>(finish - start).count();
            std::cout << "RESULT " << hit << " " << count << " " << elapsed_ns << " "
                      << checksum << std::endl;
            break;
        }
    }
    return 0;
}
