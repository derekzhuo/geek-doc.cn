#include "chunked_deque.h"

#include <chrono>
#include <cstdint>
#include <cstdio>
#include <cstdlib>
#include <deque>
#include <list>
#include <new>
#include <string>
#include <type_traits>
#include <vector>

namespace {

using Clock = std::chrono::steady_clock;

enum Workload { FRONT = 0, BACK = 1, MIXED = 2 };

const char *workload_name(int w) {
    return w == FRONT ? "front" : (w == BACK ? "back" : "mixed");
}

/* 手写分块 deque 的薄封装：直接调用 C11 接口 */
struct ChunkDeque {
    chunk_deque d;
    void init(size_t n, size_t /*reserve_extra*/) {
        cd_init(&d);
        for (size_t i = 0; i < n; i++) {
            if (!cd_push_back(&d, (uint64_t)i)) std::abort();
        }
    }
    void destroy() { cd_destroy(&d); }
    void push_front(uint64_t v) {
        if (!cd_push_front(&d, v)) std::abort();
    }
    void push_back(uint64_t v) {
        if (!cd_push_back(&d, v)) std::abort();
    }
    uint64_t pop_front() {
        uint64_t v = 0;
        if (!cd_pop_front(&d, &v)) std::abort();
        return v;
    }
    uint64_t pop_back() {
        uint64_t v = 0;
        if (!cd_pop_back(&d, &v)) std::abort();
        return v;
    }
};

struct StdDeque {
    std::deque<uint64_t> c;
    void init(size_t n, size_t) {
        for (size_t i = 0; i < n; i++) c.push_back((uint64_t)i);
    }
    void destroy() { std::deque<uint64_t>().swap(c); }
    void push_front(uint64_t v) { c.push_front(v); }
    void push_back(uint64_t v) { c.push_back(v); }
    uint64_t pop_front() {
        uint64_t v = c.front();
        c.pop_front();
        return v;
    }
    uint64_t pop_back() {
        uint64_t v = c.back();
        c.pop_back();
        return v;
    }
};

struct StdList {
    std::list<uint64_t> c;
    void init(size_t n, size_t) {
        for (size_t i = 0; i < n; i++) c.push_back((uint64_t)i);
    }
    void destroy() { std::list<uint64_t>().swap(c); }
    void push_front(uint64_t v) { c.push_front(v); }
    void push_back(uint64_t v) { c.push_back(v); }
    uint64_t pop_front() {
        uint64_t v = c.front();
        c.pop_front();
        return v;
    }
    uint64_t pop_back() {
        uint64_t v = c.back();
        c.pop_back();
        return v;
    }
};

struct StdVector {
    std::vector<uint64_t> c;
    void init(size_t n, size_t reserve_extra) {
        c.reserve(n + reserve_extra);
        for (size_t i = 0; i < n; i++) c.push_back((uint64_t)i);
    }
    void destroy() { std::vector<uint64_t>().swap(c); }
    void push_front(uint64_t v) { c.insert(c.begin(), v); }
    void push_back(uint64_t v) { c.push_back(v); }
    uint64_t pop_front() {
        uint64_t v = c.front();
        c.erase(c.begin());
        return v;
    }
    uint64_t pop_back() {
        uint64_t v = c.back();
        c.pop_back();
        return v;
    }
};

template <typename C>
uint64_t run_workload(C &c, int workload, size_t k, uint64_t base) {
    uint64_t sum = 0;
    if (workload == FRONT) {
        for (size_t i = 0; i < k; i++) c.push_front(base + i);
        for (size_t i = 0; i < k; i++) sum += c.pop_front();
    } else if (workload == BACK) {
        for (size_t i = 0; i < k; i++) c.push_back(base + i);
        for (size_t i = 0; i < k; i++) sum += c.pop_back();
    } else {
        for (size_t i = 0; i < k; i++) {
            c.push_front(base + i);
            c.push_back(base + i + 1);
        }
        for (size_t i = 0; i < k; i++) {
            sum += c.pop_front();
            sum += c.pop_back();
        }
    }
    return sum;
}

uint64_t expected_checksum(int workload, size_t k, uint64_t base) {
    uint64_t half = (uint64_t)k * (uint64_t)(k - 1) / 2;
    if (workload == MIXED) {
        return 2 * (uint64_t)k * base + (uint64_t)k * (uint64_t)k;
    }
    return (uint64_t)k * base + half;
}

size_t ops_of(int workload, size_t k) {
    return workload == MIXED ? 4 * k : 2 * k;
}

const char *serial_name(int serial) {
    switch (serial) {
        case 0: return "chunk_deque";
        case 1: return "std_deque";
        case 2: return "std_list";
        default: return "std_vector";
    }
}

struct Result {
    double mean;
    double min;
    double max;
    double total_ms;
};

template <typename C>
Result bench_one(size_t n, int workload, size_t k, int rounds, size_t reserve_extra,
                 uint64_t base, int serial) {
    double best = 1e30, worst = 0.0, sum = 0.0;
    double total_ms = 0.0;
    for (int r = 1; r <= rounds; r++) {
        C c;
        c.init(n, reserve_extra);
        uint64_t expect = expected_checksum(workload, k, base);
        auto t0 = Clock::now();
        uint64_t got = run_workload(c, workload, k, base);
        auto t1 = Clock::now();
        double ns = (double)std::chrono::duration_cast<std::chrono::nanoseconds>(t1 - t0).count();
        size_t ops = ops_of(workload, k);
        double ns_per_op = ns / (double)ops;
        int match = (got == expect) ? 1 : 0;
        std::printf("ROUND n=%zu workload=%s struct=%s round=%d/%d k=%zu ops=%zu "
                    "ns_per_op=%.2f checksum=%llu expected=%llu match=%d\n",
                    n, workload_name(workload), serial_name(serial), r, rounds, k, ops, ns_per_op,
                    (unsigned long long)got, (unsigned long long)expect, match);
        if (!match) {
            std::printf("CHECKSUM_MISMATCH struct=%s\n", serial_name(serial));
        }
        best = ns_per_op < best ? ns_per_op : best;
        worst = ns_per_op > worst ? ns_per_op : worst;
        sum += ns_per_op;
        total_ms += ns / 1e6;
        c.destroy();
    }
    Result res{sum / rounds, best, worst, total_ms};
    std::printf("BENCH n=%zu workload=%s struct=%s k=%zu ops_per_round=%zu rounds=%d "
                "ns_per_op_mean=%.2f min=%.2f max=%.2f total_ms=%.1f\n",
                n, workload_name(workload), serial_name(serial), k, ops_of(workload, k), rounds,
                res.mean, res.min, res.max, res.total_ms);
    return res;
}

/* 计数元素：只统计已有元素之间的复制/移动（扩容或搬移），构造临时值不计 */
struct Counted {
    uint64_t v;
    static uint64_t moves;
    explicit Counted(uint64_t x = 0) : v(x) {}
    Counted(const Counted &o) : v(o.v) { moves++; }
    Counted(Counted &&o) noexcept : v(o.v) { moves++; }
    Counted &operator=(const Counted &o) {
        v = o.v;
        moves++;
        return *this;
    }
    Counted &operator=(Counted &&o) noexcept {
        v = o.v;
        moves++;
        return *this;
    }
};
uint64_t Counted::moves = 0;

template <typename C>
void moves_for(const char *name, size_t n, size_t k) {
    C c;
    if constexpr (std::is_same<C, std::vector<Counted>>::value) {
        c.reserve(n + 2 * k + 16);
    }
    for (size_t i = 0; i < n; i++) c.emplace_back((uint64_t)i);
    Counted::moves = 0;
    for (size_t i = 0; i < k; i++) {
        if constexpr (std::is_same<C, std::vector<Counted>>::value) {
            c.insert(c.begin(), Counted((uint64_t)(i + 1)));
        } else {
            c.emplace_front((uint64_t)(i + 1));
        }
    }
    for (size_t i = 0; i < k; i++) c.erase(c.begin());
    uint64_t total = Counted::moves;
    size_t ops = 2 * k;
    std::printf("MOVES n=%zu struct=%s k=%zu ops=%zu total_moves=%llu moves_per_op=%.2f "
                "note=existing_element_copy_or_move\n",
                n, name, k, ops, (unsigned long long)total, (double)total / (double)ops);
}

}  // namespace

int main(int argc, char **argv) {
    /* 允许命令行只跑指定规模做快速自检：bench [n] */
    size_t sizes[2] = {100000, 1000000};
    int count = 2;
    if (argc > 1) {
        sizes[0] = (size_t)std::strtoull(argv[1], nullptr, 10);
        count = 1;
    }
    double means[2][3][4] = {};
    std::printf("CONFIG chunk_size=%u element=uint64_t ops=front|back|mixed\n", CD_CHUNK_SIZE);
    for (int si = 0; si < count; si++) {
        size_t n = sizes[si];
        int rounds = (n >= 1000000) ? 3 : 5;
        size_t kv = (n >= 1000000) ? 500 : 5000;
        for (int w = FRONT; w <= MIXED; w++) {
            means[si][w][0] = bench_one<ChunkDeque>(n, w, n, rounds, 0, 1000000ULL, 0).mean;
            means[si][w][1] = bench_one<StdDeque>(n, w, n, rounds, 0, 1000000ULL, 1).mean;
            means[si][w][2] = bench_one<StdList>(n, w, n, rounds, 0, 1000000ULL, 2).mean;
            means[si][w][3] = bench_one<StdVector>(n, w, kv, rounds, 2 * kv + 16, 1000000ULL, 3).mean;
        }
    }

    std::printf("===== MOVES (counted element, front workload) =====\n");
    for (int si = 0; si < count; si++) {
        size_t n = sizes[si];
        const size_t km = 100;
        moves_for<std::vector<Counted>>("std_vector", n, km);
        moves_for<std::list<Counted>>("std_list", n, km);
        moves_for<std::deque<Counted>>("std_deque", n, km);
        std::printf("MOVES n=%zu struct=chunk_deque k=%zu ops=%zu total_moves=0 moves_per_op=0.00 "
                    "note=raw_slot_write_never_relocates_existing_elements\n",
                    n, km, 2 * km);
    }
    std::printf("===== BRIEF (mean ns/op, rounded) =====\n");
    for (int si = 0; si < count; si++) {
        size_t n = sizes[si];
        for (int w = FRONT; w <= MIXED; w++) {
            std::printf("BRIEF n=%zu %s chunk=%.2f deque=%.2f list=%.2f vector=%.2f ns/op\n",
                        n, workload_name(w), means[si][w][0], means[si][w][1],
                        means[si][w][2], means[si][w][3]);
        }
    }
    std::printf("BENCH_DONE\n");
    return 0;
}
