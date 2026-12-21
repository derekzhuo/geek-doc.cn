#include <algorithm>
#include <chrono>
#include <cstdint>
#include <cstdio>
#include <cstdlib>
#include <cstring>
#include <iomanip>
#include <iostream>
#include <memory>
#include <stdexcept>
#include <string>
#include <vector>

#include "layouts.h"

#if defined(__GNUC__) || defined(__clang__)
#define DS_NOINLINE __attribute__((noinline))
#define DS_FORCE_RESULT(value) __asm__ volatile("" : "+r"(value))
#else
#error "This experiment requires GCC or Clang"
#endif

using Clock = std::chrono::steady_clock;

template <typename T>
DS_NOINLINE uint64_t scan_all(const T *items, size_t n) {
    uint64_t sum = 0;
    for (size_t i = 0; i < n; ++i) {
        sum += items[i].timestamp;
        sum += items[i].reading;
        sum += items[i].status;
        sum += items[i].flags;
        sum += items[i].kind;
    }
    DS_FORCE_RESULT(sum);
    return sum;
}

template <typename T>
DS_NOINLINE uint64_t scan_hot_timestamp(const T *items, size_t n) {
    uint64_t sum = 0;
    for (size_t i = 0; i < n; ++i) {
        sum += items[i].timestamp;
    }
    DS_FORCE_RESULT(sum);
    return sum;
}

struct Case {
    std::string name;
    size_t n = 0;
    size_t span_bytes = 0;
    size_t base_offset_mod_64 = 0;
    void *data = nullptr;
    std::unique_ptr<void, void (*)(void *)> memory{nullptr, std::free};
    uint64_t (*all)(const void *, size_t) = nullptr;
    uint64_t (*hot)(const void *, size_t) = nullptr;
    std::vector<uint64_t> all_samples;
    std::vector<uint64_t> hot_samples;
    uint64_t all_checksum = 0;
    uint64_t hot_checksum = 0;
};

template <typename T>
uint64_t all_adapter(const void *data, size_t n) {
    return scan_all(static_cast<const T *>(data), n);
}

template <typename T>
uint64_t hot_adapter(const void *data, size_t n) {
    return scan_hot_timestamp(static_cast<const T *>(data), n);
}

template <typename T>
void initialize_item(T *item, size_t i) {
    item->timestamp = 1000ULL + i * 3ULL;
    item->reading = (i * 2654435761ULL) ^ 0x9e3779b97f4a7c15ULL;
    item->status = static_cast<uint32_t>(i * 17U + 7U);
    item->flags = static_cast<uint16_t>(i & 0xffffU);
    item->kind = static_cast<uint8_t>(i & 0xffU);
}

template <typename T>
Case make_case(const char *name, size_t base_n, size_t budget_bytes,
               size_t rounds) {
    Case c;
    c.name = name;
    c.n = budget_bytes == 0 ? base_n : budget_bytes / sizeof(T);
    c.span_bytes = c.n * sizeof(T);
    c.all = all_adapter<T>;
    c.hot = hot_adapter<T>;
    c.all_samples.reserve(rounds);
    c.hot_samples.reserve(rounds);

    const size_t allocation_bytes = ((c.span_bytes + 63U) / 64U) * 64U;
    void *raw = nullptr;
    if (posix_memalign(&raw, 64, allocation_bytes) != 0) {
        throw std::runtime_error("posix_memalign failed");
    }
    c.memory.reset(raw);
    c.data = raw;
    c.base_offset_mod_64 = reinterpret_cast<uintptr_t>(raw) % 64U;

    auto *items = static_cast<T *>(raw);
    for (size_t i = 0; i < c.n; ++i) {
        initialize_item(&items[i], i);
    }
    return c;
}

struct MedianRange {
    uint64_t min;
    uint64_t median;
    uint64_t max;
};

MedianRange summarize(std::vector<uint64_t> values) {
    std::sort(values.begin(), values.end());
    return {values.front(), values[values.size() / 2], values.back()};
}

const char *compiler_name() {
#if defined(__clang__)
    return "clang++";
#elif defined(__GNUC__)
    return "g++";
#else
    return "unknown";
#endif
}

int main(int argc, char **argv) {
    size_t base_n = 4000000;
    size_t rounds = 9;
    size_t budget_bytes = 0;

    for (int i = 1; i < argc; ++i) {
        const std::string arg = argv[i];
        auto next = [&](const char *flag) -> size_t {
            if (i + 1 >= argc) {
                throw std::runtime_error(std::string("missing value for ") + flag);
            }
            return std::stoull(argv[++i]);
        };
        if (arg == "--n") {
            base_n = next("--n");
        } else if (arg == "--rounds") {
            rounds = next("--rounds");
        } else if (arg == "--budget-bytes") {
            budget_bytes = next("--budget-bytes");
        } else {
            std::cerr << "unknown argument: " << arg << "\n";
            return 2;
        }
    }

    if (base_n == 0 || rounds == 0 || rounds % 2 == 0) {
        std::cerr << "--n must be positive and --rounds must be odd\n";
        return 2;
    }
    if (budget_bytes != 0 && budget_bytes < 40) {
        std::cerr << "--budget-bytes is too small for one Scattered element\n";
        return 2;
    }

    std::vector<Case> cases;
    cases.reserve(3);
    cases.push_back(make_case<Ordered>("Ordered", base_n, budget_bytes, rounds));
    cases.push_back(
        make_case<Interleaved>("Interleaved", base_n, budget_bytes, rounds));
    cases.push_back(
        make_case<Scattered>("Scattered", base_n, budget_bytes, rounds));

    std::cout << "BENCH compiler=" << compiler_name()
              << " mode=" << (budget_bytes == 0 ? "same_n" : "equal_span")
              << " base_n=" << base_n << " budget_bytes=" << budget_bytes
              << " rounds=" << rounds << "\n";
    for (const auto &c : cases) {
        std::cout << "ELEMENT layout=" << c.name << " n=" << c.n
                  << " sizeof=" << c.span_bytes / c.n
                  << " span_bytes=" << c.span_bytes
                  << " base_offset_mod_64=" << c.base_offset_mod_64 << "\n";
    }

    for (auto &c : cases) {
        c.hot_checksum = c.hot(c.data, c.n);
        c.all_checksum = c.all(c.data, c.n);
    }

    for (size_t round = 0; round < rounds; ++round) {
        for (size_t step = 0; step < cases.size(); ++step) {
            const size_t index = (round + step) % cases.size();
            Case &c = cases[index];

            auto t0 = Clock::now();
            const uint64_t hot_value = c.hot(c.data, c.n);
            auto t1 = Clock::now();
            const uint64_t hot_ns =
                std::chrono::duration_cast<std::chrono::nanoseconds>(t1 - t0)
                    .count();
            if (c.hot_samples.empty()) {
                c.hot_checksum = hot_value;
            } else if (hot_value != c.hot_checksum) {
                std::cerr << c.name << ": hot checksum changed\n";
                return 1;
            }
            c.hot_samples.push_back(static_cast<uint64_t>(hot_ns));
            std::cout << "ROUND layout=" << c.name << " kernel=hot round=" << round
                      << " elapsed_ns=" << hot_ns << " checksum=" << hot_value
                      << "\n";

            t0 = Clock::now();
            const uint64_t all_value = c.all(c.data, c.n);
            t1 = Clock::now();
            const uint64_t all_ns =
                std::chrono::duration_cast<std::chrono::nanoseconds>(t1 - t0)
                    .count();
            if (c.all_samples.empty()) {
                c.all_checksum = all_value;
            } else if (all_value != c.all_checksum) {
                std::cerr << c.name << ": all checksum changed\n";
                return 1;
            }
            c.all_samples.push_back(static_cast<uint64_t>(all_ns));
            std::cout << "ROUND layout=" << c.name << " kernel=all round=" << round
                      << " elapsed_ns=" << all_ns << " checksum=" << all_value
                      << "\n";
        }
    }

    for (const auto &c : cases) {
        for (const char *kernel : {"hot", "all"}) {
            const bool is_hot = std::strcmp(kernel, "hot") == 0;
            const MedianRange range =
                summarize(is_hot ? c.hot_samples : c.all_samples);
            const uint64_t checksum = is_hot ? c.hot_checksum : c.all_checksum;
            const double ns_per_element =
                static_cast<double>(range.median) / static_cast<double>(c.n);
            const double million_elements_per_s =
                static_cast<double>(c.n) * 1000.0 /
                static_cast<double>(range.median);
            const double span_mib =
                static_cast<double>(c.span_bytes) / 1048576.0;
            const double span_gib_per_s =
                static_cast<double>(c.span_bytes) * 1000000000.0 /
                (static_cast<double>(range.median) * 1073741824.0);

            std::cout << "SUMMARY layout=" << c.name << " kernel=" << kernel
                      << " n=" << c.n << " sizeof=" << c.span_bytes / c.n
                      << " rounds=" << rounds << " min_ns=" << range.min
                      << " median_ns=" << range.median << " max_ns=" << range.max
                      << std::fixed << std::setprecision(6)
                      << " ns_per_element=" << ns_per_element
                      << " million_elements_per_s=" << million_elements_per_s
                      << " span_mib=" << span_mib
                      << " span_gib_per_s=" << span_gib_per_s << std::defaultfloat
                      << " checksum=" << checksum << "\n";
        }
    }

    std::cout << "BENCH PASS: all rounds returned stable checksums\n";
    return 0;
}
