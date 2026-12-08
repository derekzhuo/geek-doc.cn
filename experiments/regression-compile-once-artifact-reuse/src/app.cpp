// Regression workload used to compare per-worker private builds against a
// single prebuilt read-only ELF shared by many workers.
//
// The seed is taken from argv at run time on purpose: it must never be baked
// into the binary, so the same shared ELF can be launched with different seeds
// and produce different deterministic results.
#include <cstdint>
#include <cstdio>
#include <cstdlib>
#include <utility>

// Thousands of independent, shallow template instances give the translation
// unit a non-trivial compile cost so that "compile once vs compile N times" is
// measurable. Instantiation breadth (not recursion depth) drives the cost, so
// the default -ftemplate-depth=900 limit is never approached.
template <int I>
struct Cell {
  static constexpr uint64_t v =
      ((uint64_t)I * 0x9E3779B97F4A7C15ULL) ^ (uint64_t)(I << 13);
};

template <int... Is>
static constexpr uint64_t blend(std::integer_sequence<int, Is...>, uint64_t x) {
  return (x ^ ... ^ (Cell<Is>::v + (uint64_t)Is));
}

static uint64_t deterministic_check(uint64_t seed) {
  uint64_t v = blend(std::make_integer_sequence<int, 160>{}, seed);
  for (int round = 0; round < 2000; ++round) {
    v ^= (uint64_t)round * 0x9E3779B97F4A7C15ULL;
    v = (v << 13) | (v >> 51);
    v *= 0xD1B54A32D192ED03ULL;
  }
  return v;
}

int main(int argc, char** argv) {
  if (argc != 2) {
    std::fprintf(stderr, "usage: %s <seed>\n", argv[0]);
    return 2;
  }
  uint64_t seed = std::strtoull(argv[1], nullptr, 10);
  uint64_t check = deterministic_check(seed);
  std::printf("SEED=%llu CHECK=%016llx\n",
              static_cast<unsigned long long>(seed),
              static_cast<unsigned long long>(check));
  return 0;
}
