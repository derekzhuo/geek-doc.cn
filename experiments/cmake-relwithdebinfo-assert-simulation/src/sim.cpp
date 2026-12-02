// Assertion visibility vs. build type lab.
//
// Two kinds of checks sit on the same hot loop:
//   1. standard assert()            -> compiled out whenever NDEBUG is defined
//   2. SIM_CHECK, a project macro   -> active in every build type
// Run with argument "fail" to inject an invariant violation, otherwise the
// program runs a fixed workload and prints throughput.
#include <cstdint>
#include <cstdio>
#include <cstdlib>
#include <cassert>
#include <chrono>
#include <string_view>

#define SIM_CHECK(cond)                                                       \
    do {                                                                      \
        if (!(cond)) {                                                        \
            std::fprintf(stderr,                                             \
                         "SIM_CHECK failed: %s at %s:%d\n", #cond,           \
                         __FILE__, __LINE__);                                \
            std::abort();                                                     \
        }                                                                     \
    } while (0)

static constexpr std::uint64_t ITERATIONS = 200'000'000ULL;

int main(int argc, char** argv) {
    const bool inject_failure = argc > 1 && std::string_view(argv[1]) == "fail";

#ifdef NDEBUG
    std::printf("NDEBUG=defined assert_enabled=0\n");
#else
    std::printf("NDEBUG=undefined assert_enabled=1\n");
#endif

    std::uint64_t state = 0x12345678ULL;
    std::uint64_t invariant = 1;
    if (inject_failure)
        invariant = 0;

    // The standard assert only stops the program in builds without NDEBUG.
    assert(invariant == 1 && "standard assert: injected invariant violation");

    // The project check is independent of NDEBUG and fires everywhere.
    if (inject_failure)
        SIM_CHECK(invariant == 1);

    const auto t0 = std::chrono::steady_clock::now();
    for (std::uint64_t i = 0; i < ITERATIONS; ++i) {
        // Deterministic LCG-style workload; the accumulated state is printed
        // so the optimizer cannot eliminate the loop.
        state = state * 6364136223846793005ULL + 1442695040888963407ULL;
        state ^= state >> 23;
    }
    const auto t1 = std::chrono::steady_clock::now();
    const double seconds =
        std::chrono::duration_cast<std::chrono::duration<double>>(t1 - t0).count();

    std::printf("checksum=%llu\n", static_cast<unsigned long long>(state));
    std::printf("iterations=%llu elapsed=%.4f throughput=%.2f Miter/s\n",
                static_cast<unsigned long long>(ITERATIONS), seconds,
                ITERATIONS / seconds / 1e6);
    return 0;
}
