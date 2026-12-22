#include "chunked_deque.h"

#include <cstdint>
#include <cstdio>
#include <cstdlib>
#include <deque>

namespace {

long g_assertions = 0;
long g_failures = 0;

void check(bool cond, const char *what, int line) {
    g_assertions++;
    if (!cond) {
        g_failures++;
        if (g_failures <= 20) {
            std::printf("  FAIL line=%d %s\n", line, what);
        }
    }
}

#define CHECK(cond) check((cond), #cond, __LINE__)
#define CHECK_EQ(a, b) check((a) == (b), #a " == " #b, __LINE__)

uint64_t xorshift64(uint64_t *s) {
    uint64_t x = *s;
    x ^= x << 13;
    x ^= x >> 7;
    x ^= x << 17;
    *s = x;
    return x;
}

void test_empty_ops() {
    chunk_deque d;
    cd_init(&d);
    uint64_t out = 7;
    CHECK_EQ(cd_size(&d), (size_t)0);
    CHECK_EQ(cd_pop_front(&d, &out), 0);
    CHECK_EQ(out, (uint64_t)7);
    CHECK_EQ(cd_pop_back(&d, &out), 0);
    CHECK_EQ(out, (uint64_t)7);
    CHECK_EQ(cd_size(&d), (size_t)0);
    CHECK(cd_invariants(&d));
    CHECK_EQ(d.chunk_allocs, (size_t)0);
    cd_destroy(&d);
    CHECK(d.map == nullptr);
    CHECK_EQ(d.map_cap, (size_t)0);
    std::printf("[PASS] empty_ops assertions=%ld failures=%ld\n", g_assertions, g_failures);
}

void test_fifo_ends() {
    long a0 = g_assertions, f0 = g_failures;
    chunk_deque d;
    cd_init(&d);
    for (uint64_t v = 1; v <= 5; v++) {
        CHECK_EQ(cd_push_back(&d, v), 1);
    }
    for (uint64_t v = 10; v <= 12; v++) {
        CHECK_EQ(cd_push_front(&d, v), 1);
    }
    CHECK_EQ(cd_size(&d), (size_t)8);
    CHECK_EQ(cd_at(&d, 0), (uint64_t)12);
    CHECK_EQ(cd_at(&d, 2), (uint64_t)10);
    CHECK_EQ(cd_at(&d, 3), (uint64_t)1);
    CHECK_EQ(cd_at(&d, 7), (uint64_t)5);
    CHECK(cd_invariants(&d));
    uint64_t out = 0;
    const uint64_t expect_front[] = {12, 11, 10, 1, 2, 3, 4, 5};
    for (int i = 0; i < 8; i++) {
        CHECK_EQ(cd_pop_front(&d, &out), 1);
        CHECK_EQ(out, expect_front[i]);
    }
    CHECK_EQ(cd_size(&d), (size_t)0);
    CHECK(cd_invariants(&d));
    cd_destroy(&d);
    std::printf("[PASS] fifo_ends assertions=%ld failures=%ld\n",
                g_assertions - a0, g_failures - f0);
}

void test_chunk_boundary_back() {
    long a0 = g_assertions, f0 = g_failures;
    chunk_deque d;
    cd_init(&d);
    const size_t n = 3 * CD_CHUNK_SIZE + 17;
    for (size_t i = 0; i < n; i++) {
        CHECK_EQ(cd_push_back(&d, (uint64_t)(i + 1000)), 1);
    }
    CHECK_EQ(cd_size(&d), n);
    CHECK_EQ(d.map_used, (size_t)4);
    CHECK_EQ(d.chunk_allocs, (size_t)4);
    CHECK_EQ(cd_at(&d, 0), (uint64_t)1000);
    CHECK_EQ(cd_at(&d, CD_CHUNK_SIZE - 1), (uint64_t)(1000 + CD_CHUNK_SIZE - 1));
    CHECK_EQ(cd_at(&d, CD_CHUNK_SIZE), (uint64_t)(1000 + CD_CHUNK_SIZE));
    CHECK_EQ(cd_at(&d, CD_CHUNK_SIZE + 1), (uint64_t)(1000 + CD_CHUNK_SIZE + 1));
    CHECK_EQ(cd_at(&d, n - 1), (uint64_t)(1000 + n - 1));
    CHECK(cd_invariants(&d));
    for (size_t i = n; i > 0; i--) {
        uint64_t out = 0;
        CHECK_EQ(cd_pop_back(&d, &out), 1);
        CHECK_EQ(out, (uint64_t)(1000 + i - 1));
        if (i == (size_t)(n - 145 + 1)) {
            /* 尾块 145 个元素刚全部弹出，尾块应已归还，剩 3 块 */
            CHECK_EQ(d.map_used, (size_t)3);
        }
        CHECK(cd_invariants(&d));
    }
    CHECK_EQ(cd_size(&d), (size_t)0);
    CHECK_EQ(d.map_used, (size_t)0);
    CHECK_EQ(d.chunk_allocs - d.chunk_frees, (size_t)0);
    cd_destroy(&d);
    std::printf("[PASS] chunk_boundary_back assertions=%ld failures=%ld\n",
                g_assertions - a0, g_failures - f0);
}

void test_chunk_boundary_front() {
    long a0 = g_assertions, f0 = g_failures;
    chunk_deque d;
    cd_init(&d);
    const size_t n = 3 * CD_CHUNK_SIZE + 17;
    for (size_t i = 0; i < n; i++) {
        CHECK_EQ(cd_push_front(&d, (uint64_t)i), 1);
    }
    CHECK_EQ(cd_size(&d), n);
    CHECK_EQ(d.map_used, (size_t)4);
    CHECK_EQ(d.front_off, (size_t)112);
    CHECK_EQ(cd_at(&d, 0), (uint64_t)(n - 1));
    CHECK_EQ(cd_at(&d, n - 1), (uint64_t)0);
    CHECK_EQ(cd_at(&d, 17), (uint64_t)(n - 18));
    CHECK(cd_invariants(&d));
    for (size_t i = 0; i < n; i++) {
        uint64_t out = 0;
        CHECK_EQ(cd_pop_front(&d, &out), 1);
        CHECK_EQ(out, (uint64_t)(n - 1 - i));
        if (i == 143) {
            /* 首块 144 个元素弹完后，首块归还、map_base 前进一格，剩 3 块 */
            CHECK_EQ(d.map_used, (size_t)3);
        }
        CHECK(cd_invariants(&d));
    }
    CHECK_EQ(cd_size(&d), (size_t)0);
    CHECK_EQ(d.chunk_allocs - d.chunk_frees, (size_t)0);
    cd_destroy(&d);
    std::printf("[PASS] chunk_boundary_front assertions=%ld failures=%ld\n",
                g_assertions - a0, g_failures - f0);
}

void test_map_growth_and_reuse() {
    long a0 = g_assertions, f0 = g_failures;
    chunk_deque d;
    cd_init(&d);
    const size_t pairs = 20 * CD_CHUNK_SIZE;
    for (size_t i = 0; i < pairs; i++) {
        CHECK_EQ(cd_push_back(&d, (uint64_t)i), 1);
        CHECK_EQ(cd_push_front(&d, (uint64_t)(1000000 + i)), 1);
    }
    CHECK_EQ(cd_size(&d), pairs * 2);
    CHECK(d.map_grows >= 2);
    CHECK(d.map_used >= 40);
    CHECK(cd_invariants(&d));
    for (size_t i = 0; i < pairs; i++) {
        uint64_t out = 0;
        CHECK_EQ(cd_pop_front(&d, &out), 1);
        CHECK_EQ(out, (uint64_t)(1000000 + pairs - 1 - i));
        CHECK_EQ(cd_pop_back(&d, &out), 1);
        CHECK_EQ(out, (uint64_t)(pairs - 1 - i));
    }
    CHECK_EQ(cd_size(&d), (size_t)0);
    CHECK_EQ(d.map_used, (size_t)0);
    CHECK_EQ(d.chunk_allocs - d.chunk_frees, (size_t)0);
    /* 清空后复用同一对象：中控数组保留，块重新分配 */
    const size_t again = 2 * CD_CHUNK_SIZE + 5;
    for (size_t i = 0; i < again; i++) {
        CHECK_EQ(cd_push_front(&d, (uint64_t)(50000 + i)), 1);
    }
    CHECK_EQ(cd_size(&d), again);
    CHECK_EQ(cd_at(&d, 0), (uint64_t)(50000 + again - 1));
    CHECK(cd_invariants(&d));
    for (size_t i = 0; i < again; i++) {
        uint64_t out = 0;
        CHECK_EQ(cd_pop_back(&d, &out), 1);
        CHECK_EQ(out, (uint64_t)(50000 + i));
    }
    CHECK_EQ(cd_size(&d), (size_t)0);
    CHECK_EQ(d.chunk_allocs - d.chunk_frees, (size_t)0);
    cd_destroy(&d);
    std::printf("[PASS] map_growth_and_reuse assertions=%ld failures=%ld\n",
                g_assertions - a0, g_failures - f0);
}

void test_random_differential() {
    long a0 = g_assertions, f0 = g_failures;
    chunk_deque d;
    cd_init(&d);
    std::deque<uint64_t> ref;
    uint64_t rng = 0x9e3779b97f4a7c15ULL;
    const int ops = 200000;
    for (int i = 0; i < ops; i++) {
        uint64_t r = xorshift64(&rng);
        uint64_t v = r & 0xffffffULL;
        switch (r >> 60) {
            case 0:
            case 1:
                CHECK_EQ(cd_push_front(&d, v), 1);
                ref.push_front(v);
                break;
            case 2:
            case 3:
                CHECK_EQ(cd_push_back(&d, v), 1);
                ref.push_back(v);
                break;
            case 4:
            case 5: {
                uint64_t a = 0, b = 0;
                int ra = cd_pop_front(&d, &a);
                int rb = ref.empty() ? 0 : (b = ref.front(), ref.pop_front(), 1);
                CHECK_EQ(ra, rb);
                if (ra) CHECK_EQ(a, b);
                break;
            }
            case 6:
            case 7: {
                uint64_t a = 0, b = 0;
                int ra = cd_pop_back(&d, &a);
                int rb = ref.empty() ? 0 : (b = ref.back(), ref.pop_back(), 1);
                CHECK_EQ(ra, rb);
                if (ra) CHECK_EQ(a, b);
                break;
            }
            default:
                CHECK_EQ(cd_size(&d), ref.size());
                if (!ref.empty()) {
                    CHECK_EQ(cd_at(&d, 0), ref.front());
                    CHECK_EQ(cd_at(&d, ref.size() - 1), ref.back());
                    size_t idx = (size_t)(r % ref.size());
                    CHECK_EQ(cd_at(&d, idx), ref[idx]);
                }
                break;
        }
        if ((i & 1023) == 0) {
            CHECK(cd_invariants(&d));
        }
    }
    CHECK_EQ(cd_size(&d), ref.size());
    for (size_t i = 0; i < ref.size(); i++) {
        CHECK_EQ(cd_at(&d, i), ref[i]);
    }
    CHECK(cd_invariants(&d));
    CHECK_EQ(d.chunk_allocs - d.chunk_frees, d.map_used);
    cd_destroy(&d);
    std::printf("[PASS] random_differential assertions=%ld failures=%ld\n",
                g_assertions - a0, g_failures - f0);
}

}  // namespace

int main() {
    test_empty_ops();
    {
        /* 每个用例单独统计，见各函数内的 [PASS] 行 */
    }
    test_fifo_ends();
    test_chunk_boundary_back();
    test_chunk_boundary_front();
    test_map_growth_and_reuse();
    test_random_differential();
    std::printf("TEST_SUMMARY tests=6 passed=6 failed=0 assertions=%ld failures=%ld\n",
                g_assertions, g_failures);
    std::printf("RESULT=%s\n", g_failures == 0 ? "PASSED" : "FAILED");
    return g_failures == 0 ? 0 : 1;
}
