#include "small_vec.hpp"

#include <cstdint>
#include <cstdio>
#include <cstdlib>
#include <cstring>
#include <ctime>
#include <new>
#include <string>
#include <vector>

// ---------------------------------------------------------------------------
// Global allocation counters. Replacing operator new/delete lets the benchmark
// count every heap allocation made inside a timed loop, independent of the
// container's own counters.
// ---------------------------------------------------------------------------
static unsigned long long g_new_calls = 0;
static unsigned long long g_delete_calls = 0;

void* operator new(std::size_t size) {
    ++g_new_calls;
    void* p = std::malloc(size == 0 ? 1 : size);
    if (p == nullptr) throw std::bad_alloc();
    return p;
}

void* operator new[](std::size_t size) {
    return ::operator new(size);
}

void operator delete(void* p) noexcept {
    if (p != nullptr) {
        ++g_delete_calls;
        std::free(p);
    }
}

void operator delete[](void* p) noexcept {
    ::operator delete(p);
}

void operator delete(void* p, std::size_t) noexcept {
    ::operator delete(p);
}

void operator delete[](void* p, std::size_t) noexcept {
    ::operator delete(p);
}

using ds017::SmallVec;

static constexpr int kSizes[] = {1, 2, 4, 8, 12, 16};
static constexpr std::size_t kThresholds[] = {0, 2, 4, 8, 16};
static constexpr unsigned long long kOpsPerRound = 200000;
static constexpr int kRounds = 7;
static constexpr unsigned long long kWarmupOps = 20000;

static std::size_t expected_allocs(std::size_t inline_cap, std::size_t k) {
    std::size_t cap = inline_cap;
    std::size_t allocs = 0;
    while (cap < k) {
        cap = cap == 0 ? 1 : cap * 2;
        ++allocs;
    }
    return allocs;
}

static double elapsed_ns(const timespec& a, const timespec& b) {
    return static_cast<double>(b.tv_sec - a.tv_sec) * 1e9 +
           static_cast<double>(b.tv_nsec - a.tv_nsec);
}

template <std::size_t N>
static std::uint64_t lifecycle(std::uint64_t seed, int k) {
    SmallVec<std::uint64_t, N> v;
    for (int i = 0; i < k; ++i) {
        v.push_back(seed + static_cast<std::uint64_t>(i));
    }
    std::uint64_t sum = 0;
    for (int i = 0; i < k; ++i) {
        sum += v[static_cast<std::size_t>(i)];
    }
    return sum;
}

static std::uint64_t stdvec_lifecycle(std::uint64_t seed, int k) {
    std::vector<std::uint64_t> v;
    for (int i = 0; i < k; ++i) {
        v.push_back(seed + static_cast<std::uint64_t>(i));
    }
    std::uint64_t sum = 0;
    for (int i = 0; i < k; ++i) {
        sum += v[static_cast<std::size_t>(i)];
    }
    return sum;
}

static std::uint64_t expected_round_checksum(std::uint64_t base, int k) {
    const std::uint64_t count = static_cast<std::uint64_t>(kOpsPerRound);
    const std::uint64_t kk = static_cast<std::uint64_t>(k);
    const std::uint64_t half = kk * static_cast<std::uint64_t>(k - 1) / 2;
    const std::uint64_t sum_i = (count / 2) * (2 * base + count - 1);
    return kk * sum_i + count * half;
}

template <std::size_t N>
static bool run_combo(int k) {
    const bool expected_ok = expected_allocs(N, static_cast<std::size_t>(k)) <= 8;
    if (!expected_ok) return false;
    const std::size_t exp_alloc = expected_allocs(N, static_cast<std::size_t>(k));

    std::uint64_t warm = 0;
    for (unsigned long long i = 0; i < kWarmupOps; ++i) {
        warm += lifecycle<N>(i, k);
    }
    if (warm == 0xdeadbeefULL && k == -1) std::printf("unreachable\n");

    double sum_ns = 0.0;
    double min_ns = 1e30;
    double max_ns = 0.0;
    bool ok = true;
    for (int round = 1; round <= kRounds; ++round) {
        const std::uint64_t base = static_cast<std::uint64_t>(round) * kOpsPerRound;
        const std::uint64_t expected = expected_round_checksum(base, k);
        g_new_calls = 0;
        g_delete_calls = 0;
        ds017::reset_heap_counters();
        std::uint64_t checksum = 0;

        timespec t0{};
        timespec t1{};
        clock_gettime(CLOCK_MONOTONIC, &t0);
        for (unsigned long long i = 0; i < kOpsPerRound; ++i) {
            checksum += lifecycle<N>(i + base, k);
        }
        clock_gettime(CLOCK_MONOTONIC, &t1);

        const unsigned long long new_calls = g_new_calls;
        const unsigned long long del_calls = g_delete_calls;
        const unsigned long long internal_allocs = ds017::heap_alloc_calls;
        const double ns = elapsed_ns(t0, t1) / static_cast<double>(kOpsPerRound);
        const bool checksum_match = checksum == expected;
        const bool internal_match = internal_allocs == new_calls;
        const bool alloc_match = new_calls == static_cast<unsigned long long>(exp_alloc) * kOpsPerRound;
        const bool free_match = del_calls == static_cast<unsigned long long>(exp_alloc) * kOpsPerRound;
        const bool balanced = ds017::heap_alloc_calls == ds017::heap_free_calls;
        const bool round_ok = checksum_match && internal_match && alloc_match && free_match && balanced;
        if (!round_ok) ok = false;
        sum_ns += ns;
        if (ns < min_ns) min_ns = ns;
        if (ns > max_ns) max_ns = ns;
        std::printf("ROUND N=%zu k=%d round=%d/%d ops=%llu ns_per_op=%.2f allocs_per_op=%llu "
                    "frees_per_op=%llu checksum_match=%d internal_match=%d alloc_match=%d free_match=%d verify=%d\n",
                    N, k, round, kRounds, kOpsPerRound, ns,
                    new_calls / kOpsPerRound, del_calls / kOpsPerRound,
                    checksum_match ? 1 : 0, internal_match ? 1 : 0,
                    alloc_match ? 1 : 0, free_match ? 1 : 0, round_ok ? 1 : 0);
    }
    std::printf("MATRIX N=%zu inline_bytes=%zu k=%d object_bytes=%zu mean_ns_per_op=%.2f min=%.2f max=%.2f "
                "allocs_per_lifecycle=%zu frees_per_lifecycle=%zu verify=%d\n",
                N, N * sizeof(std::uint64_t), k, sizeof(SmallVec<std::uint64_t, N>),
                sum_ns / kRounds, min_ns, max_ns, exp_alloc, exp_alloc, ok ? 1 : 0);
    return ok;
}

static bool run_stdvec(int k) {
    const std::size_t exp_alloc = expected_allocs(0, static_cast<std::size_t>(k));
    std::uint64_t warm = 0;
    for (unsigned long long i = 0; i < kWarmupOps; ++i) warm += stdvec_lifecycle(i, k);
    if (warm == 0xdeadbeefULL && k == -1) std::printf("unreachable\n");

    double sum_ns = 0.0;
    double min_ns = 1e30;
    double max_ns = 0.0;
    bool ok = true;
    for (int round = 1; round <= kRounds; ++round) {
        const std::uint64_t base = static_cast<std::uint64_t>(round) * kOpsPerRound;
        const std::uint64_t expected = expected_round_checksum(base, k);
        g_new_calls = 0;
        g_delete_calls = 0;
        std::uint64_t checksum = 0;
        timespec t0{};
        timespec t1{};
        clock_gettime(CLOCK_MONOTONIC, &t0);
        for (unsigned long long i = 0; i < kOpsPerRound; ++i) {
            checksum += stdvec_lifecycle(i + base, k);
        }
        clock_gettime(CLOCK_MONOTONIC, &t1);
        const unsigned long long new_calls = g_new_calls;
        const unsigned long long del_calls = g_delete_calls;
        const double ns = elapsed_ns(t0, t1) / static_cast<double>(kOpsPerRound);
        const bool checksum_match = checksum == expected;
        const bool alloc_match = new_calls == static_cast<unsigned long long>(exp_alloc) * kOpsPerRound;
        const bool free_match = del_calls == static_cast<unsigned long long>(exp_alloc) * kOpsPerRound;
        const bool round_ok = checksum_match && alloc_match && free_match;
        if (!round_ok) ok = false;
        sum_ns += ns;
        if (ns < min_ns) min_ns = ns;
        if (ns > max_ns) max_ns = ns;
        std::printf("ROUND struct=std_vector k=%d round=%d/%d ops=%llu ns_per_op=%.2f allocs_per_op=%llu "
                    "checksum_match=%d alloc_match=%d verify=%d\n",
                    k, round, kRounds, kOpsPerRound, ns, new_calls / kOpsPerRound,
                    checksum_match ? 1 : 0, alloc_match ? 1 : 0, round_ok ? 1 : 0);
    }
    std::printf("STDVEC k=%d mean_ns_per_op=%.2f min=%.2f max=%.2f allocs_per_lifecycle=%zu verify=%d\n",
                k, sum_ns / kRounds, min_ns, max_ns, exp_alloc, ok ? 1 : 0);
    return ok;
}

static void probe_std_string_sso() {
    std::printf("SIZE std_string bytes=%zu\n", sizeof(std::string));
    std::printf("SIZE std_vector bytes=%zu\n", sizeof(std::vector<std::uint64_t>));
    const std::size_t lengths[] = {8, 15, 16, 32};
    for (std::size_t len : lengths) {
        g_new_calls = 0;
        g_delete_calls = 0;
        std::size_t cap = 0;
        {
            std::string s(len, 'a');
            cap = s.capacity();
        }
        std::printf("PROBE std_string len=%zu allocs=%llu frees=%llu capacity=%zu\n",
                    len, g_new_calls, g_delete_calls, cap);
    }
}

int main() {
    std::printf("BENCH_CONFIG thresholds_elements=0,2,4,8,16 thresholds_bytes=0,16,32,64,128\n");
    std::printf("BENCH_CONFIG payload_elements=1,2,4,8,12,16 payload_bytes=8,16,32,64,96,128\n");
    std::printf("BENCH_CONFIG ops_per_round=%llu rounds=%d warmup_ops=%llu element=uint64_t\n",
                kOpsPerRound, kRounds, kWarmupOps);
    probe_std_string_sso();

    bool all_ok = true;
    for (std::size_t threshold : kThresholds) {
        for (int k : kSizes) {
            bool ok = false;
            switch (threshold) {
                case 0: ok = run_combo<0>(k); break;
                case 2: ok = run_combo<2>(k); break;
                case 4: ok = run_combo<4>(k); break;
                case 8: ok = run_combo<8>(k); break;
                case 16: ok = run_combo<16>(k); break;
                default: ok = false; break;
            }
            if (!ok) all_ok = false;
        }
    }
    for (int k : kSizes) {
        if (!run_stdvec(k)) all_ok = false;
    }
    std::printf("BENCH_SUMMARY combos=30 stdvec_combos=6 failures=%d verify=%d\n",
                all_ok ? 0 : 1, all_ok ? 1 : 0);
    if (all_ok) {
        std::printf("BENCH_DONE\n");
        return 0;
    }
    std::printf("BENCH_FAILED\n");
    return 1;
}
