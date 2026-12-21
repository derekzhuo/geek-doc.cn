#include <algorithm>
#include <array>
#include <cstdint>
#include <cstdio>
#include <cstdlib>
#include <filesystem>
#include <fstream>
#include <iostream>
#include <stdexcept>
#include <string>
#include <unordered_map>
#include <vector>

#include <time.h>

namespace fs = std::filesystem;

constexpr std::array<const char *, 5> kDistributions = {
    "uniform", "sorted", "reverse", "duplicate", "skew"};

[[noreturn]] void fail(const std::string &message) {
    throw std::runtime_error(message);
}

uint64_t monotonic_ns() {
    timespec ts{};
    if (clock_gettime(CLOCK_MONOTONIC, &ts) != 0) {
        fail("clock_gettime(CLOCK_MONOTONIC) failed");
    }
    return static_cast<uint64_t>(ts.tv_sec) * 1'000'000'000ULL +
           static_cast<uint64_t>(ts.tv_nsec);
}

std::vector<uint32_t> load_u32(const fs::path &path) {
    std::ifstream input(path, std::ios::binary);
    if (!input) fail("cannot open " + path.string());
    std::vector<char> bytes((std::istreambuf_iterator<char>(input)),
                            std::istreambuf_iterator<char>());
    if (bytes.empty() || bytes.size() % 4 != 0) {
        fail("invalid uint32 file length: " + path.string());
    }
    std::vector<uint32_t> values(bytes.size() / 4);
    for (size_t i = 0; i < values.size(); ++i) {
        const auto *p = reinterpret_cast<const unsigned char *>(bytes.data() + 4 * i);
        values[i] = static_cast<uint32_t>(p[0]) |
                    (static_cast<uint32_t>(p[1]) << 8) |
                    (static_cast<uint32_t>(p[2]) << 16) |
                    (static_cast<uint32_t>(p[3]) << 24);
    }
    return values;
}

uint64_t fnv1a_u32(const std::vector<uint32_t> &values) {
    uint64_t hash = 1469598103934665603ULL;
    for (uint32_t value : values) {
        for (int byte = 0; byte < 4; ++byte) {
            hash ^= static_cast<uint64_t>((value >> (8 * byte)) & 0xffU);
            hash *= 1099511628211ULL;
        }
    }
    return hash;
}

void consume(uint64_t value) {
#if defined(__GNUC__) || defined(__clang__)
    __asm__ volatile("" : "+r"(value));
#else
    static volatile uint64_t sink;
    sink = value;
#endif
}

struct SortResult {
    uint64_t elapsed_ns;
    uint64_t checksum;
};

SortResult run_sort(const std::vector<uint32_t> &input,
                    std::vector<uint32_t> &work) {
    std::copy(input.begin(), input.end(), work.begin());
    const uint64_t begin = monotonic_ns();
    std::sort(work.begin(), work.end());
    const uint64_t end = monotonic_ns();

    if (!std::is_sorted(work.begin(), work.end())) {
        fail("sort correctness check failed");
    }
    const uint64_t checksum = fnv1a_u32(work);
    consume(checksum);
    return {end - begin, checksum};
}

struct HashResult {
    uint64_t build_ns;
    uint64_t query_ns;
    uint64_t query_checksum;
    size_t map_size;
    size_t bucket_count;
    size_t max_bucket_size;
};

HashResult run_hash(const std::vector<uint32_t> &input,
                    const std::vector<uint32_t> &query_positions) {
    std::unordered_map<uint32_t, uint32_t> table;
    table.reserve(input.size());

    const uint64_t build_begin = monotonic_ns();
    for (size_t i = 0; i < input.size(); ++i) {
        table.insert_or_assign(input[i], static_cast<uint32_t>(i));
    }
    const uint64_t build_end = monotonic_ns();

    uint64_t query_sum = 0;
    const uint64_t query_begin = monotonic_ns();
    for (uint32_t position : query_positions) {
        const auto it = table.find(input[position]);
        if (it == table.end()) fail("query unexpectedly missed");
        query_sum += it->second;
    }
    const uint64_t query_end = monotonic_ns();
    consume(query_sum);

    size_t max_bucket_size = 0;
    for (size_t bucket = 0; bucket < table.bucket_count(); ++bucket) {
        max_bucket_size = std::max(max_bucket_size, table.bucket_size(bucket));
    }

    return {build_end - build_begin, query_end - query_begin, query_sum,
            table.size(), table.bucket_count(), max_bucket_size};
}

int main(int argc, char **argv) {
    try {
        fs::path data_dir = "data";
        fs::path results_dir = "results";
        int rounds = 7;
        for (int i = 1; i < argc; ++i) {
            const std::string arg = argv[i];
            auto need_value = [&](const char *name) -> std::string {
                if (i + 1 >= argc) fail(std::string("missing value for ") + name);
                return argv[++i];
            };
            if (arg == "--data-dir") data_dir = need_value("--data-dir");
            else if (arg == "--results-dir") results_dir = need_value("--results-dir");
            else if (arg == "--rounds") rounds = std::stoi(need_value("--rounds"));
            else fail("unknown argument: " + arg);
        }
        if (rounds < 1) fail("--rounds must be >= 1");
        fs::create_directories(results_dir / "raw");

        std::array<std::vector<uint32_t>, 5> inputs;
        size_t n = 0;
        for (size_t d = 0; d < kDistributions.size(); ++d) {
            inputs[d] = load_u32(data_dir / (std::string(kDistributions[d]) + ".u32"));
            if (d == 0) n = inputs[d].size();
            if (inputs[d].size() != n) fail("dataset sizes differ");
            std::cout << "INPUT distribution=" << kDistributions[d]
                      << " n=" << inputs[d].size()
                      << " fnv1a=" << fnv1a_u32(inputs[d]) << '\n';
        }
        const auto query_positions = load_u32(data_dir / "query_positions.u32");
        for (uint32_t position : query_positions) {
            if (position >= n) fail("query position out of range");
        }

        timespec resolution{};
        clock_getres(CLOCK_MONOTONIC, &resolution);
        std::cout << "CONFIG n=" << n << " queries=" << query_positions.size()
                  << " rounds=" << rounds << " warmups=1"
                  << " clock_resolution_ns="
                  << (resolution.tv_sec * 1'000'000'000LL + resolution.tv_nsec)
                  << " uint32_keys=true hash_identity="
                  << (std::hash<uint32_t>{}(0x12345678U) == 0x12345678U) << '\n';
#if defined(_GLIBCXX_RELEASE)
        std::cout << "STDLIB libstdc++ release=" << _GLIBCXX_RELEASE << '\n';
#elif defined(_LIBCPP_VERSION)
        std::cout << "STDLIB libc++ version=" << _LIBCPP_VERSION << '\n';
#endif

        std::ofstream csv(results_dir / "raw" / "rounds.csv");
        csv << "distribution,phase,round,elapsed_ns,checksum,map_size,bucket_count,max_bucket_size,query_count\n";
        if (!csv) fail("cannot open rounds.csv for writing");

        std::vector<uint32_t> sort_work(n);
        std::array<std::array<uint64_t, 3>, 5> expected{};
        std::array<std::array<bool, 3>, 5> have_phase{};

        auto record = [&](const std::string &dist, const std::string &phase,
                          int round, uint64_t elapsed, uint64_t checksum,
                          size_t map_size, size_t bucket_count,
                          size_t max_bucket_size = 0) {
            csv << dist << ',' << phase << ',' << round << ',' << elapsed << ','
                << checksum << ',' << map_size << ',' << bucket_count << ','
                << max_bucket_size << ',' << query_positions.size() << '\n';
            std::cout << "ROUND dist=" << dist << " phase=" << phase
                      << " round=" << round << " elapsed_ns=" << elapsed
                      << " checksum=" << checksum;
            if (phase != "sort") {
                std::cout << " map_size=" << map_size
                          << " bucket_count=" << bucket_count
                          << " max_bucket_size=" << max_bucket_size;
            }
            std::cout << '\n';
        };

        for (size_t d = 0; d < kDistributions.size(); ++d) {
            const auto sort_result = run_sort(inputs[d], sort_work);
            const auto hash_result = run_hash(inputs[d], query_positions);
            std::cout << "WARMUP dist=" << kDistributions[d]
                      << " sort_ns=" << sort_result.elapsed_ns
                      << " hash_build_ns=" << hash_result.build_ns
                      << " hash_query_ns=" << hash_result.query_ns << '\n';
        }

        for (int round = 1; round <= rounds; ++round) {
            for (size_t step = 0; step < kDistributions.size(); ++step) {
                const size_t d = (step + static_cast<size_t>(round - 1)) %
                                 kDistributions.size();
                const std::string dist = kDistributions[d];
                auto check = [&](size_t phase_index, uint64_t checksum) {
                    if (!have_phase[d][phase_index]) {
                        expected[d][phase_index] = checksum;
                        have_phase[d][phase_index] = true;
                    } else if (expected[d][phase_index] != checksum) {
                        fail("checksum changed across rounds for " + dist);
                    }
                };

                if ((round + step) % 2 == 0) {
                    const auto sorted = run_sort(inputs[d], sort_work);
                    check(0, sorted.checksum);
                    record(dist, "sort", round, sorted.elapsed_ns,
                           sorted.checksum, 0, 0);
                    const auto hashed = run_hash(inputs[d], query_positions);
                    check(1, hashed.map_size);
                    check(2, hashed.query_checksum);
                    record(dist, "hash_build", round, hashed.build_ns,
                           hashed.map_size, hashed.map_size, hashed.bucket_count, hashed.max_bucket_size);
                    record(dist, "hash_query", round, hashed.query_ns,
                           hashed.query_checksum, hashed.map_size,
                           hashed.bucket_count, hashed.max_bucket_size);
                } else {
                    const auto hashed = run_hash(inputs[d], query_positions);
                    check(1, hashed.map_size);
                    check(2, hashed.query_checksum);
                    record(dist, "hash_build", round, hashed.build_ns,
                           hashed.map_size, hashed.map_size, hashed.bucket_count, hashed.max_bucket_size);
                    record(dist, "hash_query", round, hashed.query_ns,
                           hashed.query_checksum, hashed.map_size,
                           hashed.bucket_count, hashed.max_bucket_size);
                    const auto sorted = run_sort(inputs[d], sort_work);
                    check(0, sorted.checksum);
                    record(dist, "sort", round, sorted.elapsed_ns,
                           sorted.checksum, 0, 0);
                }
            }
        }
        std::cout << "PASS all sort sequences verified; all hash queries hit; "
                     "checksums stable across measured rounds\n";
        return 0;
    } catch (const std::exception &error) {
        std::cerr << "ERROR " << error.what() << '\n';
        return 1;
    }
}
