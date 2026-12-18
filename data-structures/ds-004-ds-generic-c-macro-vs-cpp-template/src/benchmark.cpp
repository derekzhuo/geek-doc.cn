#define _POSIX_C_SOURCE 200809L

#include <algorithm>
#include <cmath>
#include <cstdint>
#include <cstdio>
#include <cstdlib>
#include <fstream>
#include <iomanip>
#include <numeric>
#include <stdexcept>
#include <string>
#include <time.h>
#include <vector>

#include "adapters.hpp"

namespace {

using Stack = ds004::Adapter<uint64_t>::Stack;
using A = ds004::Adapter<uint64_t>;

#if STACK_IMPL == 1
constexpr const char *kImpl = "macro";
#elif STACK_IMPL == 2
constexpr const char *kImpl = "void_callback";
#else
constexpr const char *kImpl = "cpp_template";
#endif

struct Operation {
    bool push;
    uint64_t value;
};

struct RoundResult {
    uint64_t elapsed_ns;
    uint64_t checksum;
    size_t depth;
};

uint64_t monotonic_ns() {
    timespec ts{};
    if (clock_gettime(CLOCK_MONOTONIC, &ts) != 0) {
        throw std::runtime_error("clock_gettime failed");
    }
    return static_cast<uint64_t>(ts.tv_sec) * 1000000000ULL +
           static_cast<uint64_t>(ts.tv_nsec);
}

uint64_t next_random(uint64_t &state) {
    uint64_t z = (state += 0x9e3779b97f4a7c15ULL);
    z = (z ^ (z >> 30)) * 0xbf58476d1ce4e5b9ULL;
    z = (z ^ (z >> 27)) * 0x94d049bb133111ebULL;
    return z ^ (z >> 31);
}

void mix_checksum(uint64_t &checksum, uint64_t value) {
    checksum ^= value + 0x9e3779b97f4a7c15ULL + (checksum << 6) +
                (checksum >> 2);
}

std::vector<Operation> make_operations(size_t count, size_t &expected_depth,
                                       uint64_t &expected_checksum) {
    constexpr size_t kBaseline = 1024;
    constexpr size_t kMinDepth = 512;
    constexpr size_t kMaxDepth = 4096;

    std::vector<uint64_t> model;
    model.reserve(kMaxDepth + 1);
    for (size_t i = 0; i < kBaseline; ++i) model.push_back(i);

    std::vector<Operation> operations;
    operations.reserve(count);
    uint64_t random_state = 0x20261218ULL;
    expected_checksum = 0;

    for (size_t i = 0; i < count; ++i) {
        bool do_push;
        if (model.size() <= kMinDepth) {
            do_push = true;
        } else if (model.size() >= kMaxDepth) {
            do_push = false;
        } else {
            do_push = (next_random(random_state) & 1ULL) != 0;
        }

        if (do_push) {
            const uint64_t value = next_random(random_state);
            operations.push_back({true, value});
            model.push_back(value);
        } else {
            operations.push_back({false, 0});
            mix_checksum(expected_checksum, model.back());
            model.pop_back();
        }
    }

    expected_depth = model.size();
    return operations;
}

RoundResult run_round(const std::vector<Operation> &operations,
                       size_t expected_depth, uint64_t expected_checksum) {
    Stack stack{};
    if (!A::init(&stack)) throw std::runtime_error("init failed");
    for (uint64_t i = 0; i < 1024; ++i) {
        if (!A::push(&stack, i)) throw std::runtime_error("baseline push failed");
    }

    uint64_t checksum = 0;
    const uint64_t start = monotonic_ns();
    for (const Operation &op : operations) {
        if (op.push) {
            if (!A::push(&stack, op.value)) {
                throw std::runtime_error("benchmark push failed");
            }
        } else {
            uint64_t value = 0;
            if (!A::pop(&stack, &value)) {
                throw std::runtime_error("benchmark pop failed");
            }
            mix_checksum(checksum, value);
        }
    }
    const uint64_t elapsed = monotonic_ns() - start;

    const size_t depth = A::size(&stack);
    if (depth != expected_depth) throw std::runtime_error("depth mismatch");
    if (checksum != expected_checksum) {
        throw std::runtime_error("checksum mismatch");
    }
    A::destroy(&stack);
    return {elapsed, checksum, depth};
}

double mean(const std::vector<double> &values) {
    return std::accumulate(values.begin(), values.end(), 0.0) / values.size();
}

}  // namespace

int main(int argc, char **argv) {
    size_t rounds = 7;
    size_t operations_count = 1000000;
    std::string output_path;

    for (int i = 1; i < argc; ++i) {
        const std::string arg = argv[i];
        if (arg == "--rounds" && i + 1 < argc) {
            rounds = std::stoul(argv[++i]);
        } else if (arg == "--ops" && i + 1 < argc) {
            operations_count = std::stoul(argv[++i]);
        } else if (arg == "--output" && i + 1 < argc) {
            output_path = argv[++i];
        } else {
            std::fprintf(stderr, "usage: %s [--rounds N] [--ops N] --output FILE\n",
                         argv[0]);
            return 2;
        }
    }
    if (rounds < 5 || operations_count == 0 || output_path.empty()) return 2;

    size_t expected_depth = 0;
    uint64_t expected_checksum = 0;
    const auto operations =
        make_operations(operations_count, expected_depth, expected_checksum);

    timespec resolution{};
    if (clock_getres(CLOCK_MONOTONIC, &resolution) == 0) {
        std::printf("CLOCK_RESOLUTION_NS=%ld\n", resolution.tv_nsec);
    }

    const RoundResult warmup =
        run_round(operations, expected_depth, expected_checksum);
    std::printf(
        "WARMUP impl=%s types=%d elapsed_ns=%llu checksum=%016llx depth=%zu\n",
        kImpl, STACK_TYPE_COUNT,
        static_cast<unsigned long long>(warmup.elapsed_ns),
        static_cast<unsigned long long>(warmup.checksum), warmup.depth);

    std::vector<RoundResult> results;
    results.reserve(rounds);
    for (size_t round = 1; round <= rounds; ++round) {
        results.push_back(run_round(operations, expected_depth, expected_checksum));
    }

    std::ofstream csv(output_path);
    if (!csv) throw std::runtime_error("cannot open output CSV");
    csv << "impl,type_count,round,operations,elapsed_ns,ns_per_op,checksum,depth\n";
    csv << std::fixed << std::setprecision(6);
    for (size_t i = 0; i < results.size(); ++i) {
        const auto &r = results[i];
        csv << kImpl << ',' << STACK_TYPE_COUNT << ',' << (i + 1) << ','
            << operations_count << ','
            << r.elapsed_ns << ','
            << static_cast<double>(r.elapsed_ns) / operations_count << ','
            << std::hex << r.checksum << std::dec << ',' << r.depth << '\n';
    }
    csv.close();

    std::vector<double> samples;
    for (const auto &r : results) {
        samples.push_back(static_cast<double>(r.elapsed_ns) / operations_count);
    }
    std::vector<double> sorted = samples;
    std::sort(sorted.begin(), sorted.end());
    const double median = sorted[sorted.size() / 2];
    const double avg = mean(samples);
    double squared = 0;
    for (double x : samples) squared += (x - avg) * (x - avg);
    const double stdev = std::sqrt(squared / (samples.size() - 1));
    const double cv = stdev / avg * 100.0;

    std::printf(
        "SUMMARY impl=%s types=%d rounds=%zu ops=%zu min_ns_per_op=%.3f "
        "median_ns_per_op=%.3f max_ns_per_op=%.3f mean_ns_per_op=%.3f "
        "cv_percent=%.3f checksum=%016llx depth=%zu\n",
        kImpl, STACK_TYPE_COUNT, rounds, operations_count, sorted.front(),
        median, sorted.back(), avg, cv,
        static_cast<unsigned long long>(results.front().checksum),
        results.front().depth);
    return 0;
}
