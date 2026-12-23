#include "small_vec.hpp"

#include <cstdint>
#include <cstdio>
#include <utility>

using ds017::SmallVec;
using ds017::heap_alloc_calls;
using ds017::heap_free_calls;
using ds017::reset_heap_counters;

static int g_checks = 0;
static int g_failures = 0;
static int g_tests = 0;
static int g_passed = 0;

static void check(bool cond, const char* what) {
    ++g_checks;
    if (!cond) {
        ++g_failures;
        std::printf("CHECK_FAIL %s\n", what);
    }
}

static void finish_test(const char* name, int checks_before, int failures_before) {
    ++g_tests;
    const int c = g_checks - checks_before;
    const int f = g_failures - failures_before;
    if (f == 0) ++g_passed;
    std::printf("[PASS] %s assertions=%d failures=%d\n", name, c, f);
}

static std::size_t expected_allocs(std::size_t inline_cap, std::size_t k) {
    std::size_t cap = inline_cap;
    std::size_t allocs = 0;
    while (cap < k) {
        cap = cap == 0 ? 1 : cap * 2;
        ++allocs;
    }
    return allocs;
}

static std::size_t expected_capacity(std::size_t inline_cap, std::size_t k) {
    std::size_t cap = inline_cap;
    std::size_t size = 0;
    while (size < k) {
        if (size == cap) cap = cap == 0 ? 1 : cap * 2;
        ++size;
    }
    return cap;
}

template <std::size_t N>
static void growth_cases() {
    for (std::size_t k = 0; k <= 40; ++k) {
        reset_heap_counters();
        {
            SmallVec<std::uint64_t, N> v;
            check(v.size() == 0, "empty size");
            check(v.capacity() == N, "initial capacity");
            check(v.uses_inline_storage() == (N > 0), "initial storage flag");
            for (std::size_t i = 0; i < k; ++i) {
                v.push_back(0x1000u + static_cast<std::uint64_t>(i));
            }
            check(v.size() == k, "size after push");
            check(v.capacity() == expected_capacity(N, k), "capacity trajectory");
            check(heap_alloc_calls == expected_allocs(N, k), "allocs after push");
            for (std::size_t i = 0; i < k; ++i) {
                check(v[i] == 0x1000u + static_cast<std::uint64_t>(i), "value");
            }
            const std::uintptr_t obj = reinterpret_cast<std::uintptr_t>(&v);
            const std::uintptr_t ptr = reinterpret_cast<std::uintptr_t>(v.data());
            const bool inside = k > 0 && ptr >= obj && ptr < obj + sizeof(v);
            if (k > 0) {
                check(ptr % alignof(std::uint64_t) == 0, "alignment");
                if (N > 0 && k <= N) {
                    check(v.uses_inline_storage(), "inline flag within threshold");
                    check(inside, "pointer inside object");
                }
                if (k > N || N == 0) {
                    check(!v.uses_inline_storage(), "heap flag above threshold");
                    check(!inside, "pointer outside object");
                }
            }
        }
        check(heap_alloc_calls == expected_allocs(N, k), "allocs total");
        check(heap_free_calls == heap_alloc_calls, "every allocation freed");
    }
}

static void test_size_and_layout() {
    const int cb = g_checks, fb = g_failures;
    const std::size_t s0 = sizeof(SmallVec<std::uint64_t, 0>);
    const std::size_t s2 = sizeof(SmallVec<std::uint64_t, 2>);
    const std::size_t s4 = sizeof(SmallVec<std::uint64_t, 4>);
    const std::size_t s8 = sizeof(SmallVec<std::uint64_t, 8>);
    const std::size_t s16 = sizeof(SmallVec<std::uint64_t, 16>);
    std::printf("SIZE small_vec N=0 bytes=%zu\n", s0);
    std::printf("SIZE small_vec N=2 bytes=%zu\n", s2);
    std::printf("SIZE small_vec N=4 bytes=%zu\n", s4);
    std::printf("SIZE small_vec N=8 bytes=%zu\n", s8);
    std::printf("SIZE small_vec N=16 bytes=%zu\n", s16);
    std::printf("ALIGN small_vec N=0 bytes=%zu\n", alignof(SmallVec<std::uint64_t, 0>));
    std::printf("ALIGN small_vec N=2 bytes=%zu\n", alignof(SmallVec<std::uint64_t, 2>));
    std::printf("ALIGN small_vec N=16 bytes=%zu\n", alignof(SmallVec<std::uint64_t, 16>));
    check(s0 == 24, "sizeof N=0 is three words");
    check(s2 == 40, "sizeof N=2 adds 2 slots");
    check(s4 == 56, "sizeof N=4 adds 4 slots");
    check(s8 == 88, "sizeof N=8 adds 8 slots");
    check(s16 == 152, "sizeof N=16 adds 16 slots");
    check(alignof(SmallVec<std::uint64_t, 16>) == alignof(std::uint64_t), "align follows T");
    finish_test("size_and_layout", cb, fb);
}

static void test_growth_matrix() {
    const int cb = g_checks, fb = g_failures;
    growth_cases<0>();
    growth_cases<2>();
    growth_cases<4>();
    growth_cases<8>();
    growth_cases<16>();
    finish_test("growth_matrix", cb, fb);
}

static void test_copy_semantics() {
    const int cb = g_checks, fb = g_failures;
    reset_heap_counters();
    {
        SmallVec<std::uint64_t, 2> src;
        for (std::uint64_t i = 0; i < 20; ++i) {
            src.push_back(i * 3 + 1);
        }
        const unsigned long long allocs_before = heap_alloc_calls;
        SmallVec<std::uint64_t, 2> copy(src);
        check(copy.size() == 20, "copy size");
        check(copy.capacity() == src.capacity(), "copy capacity matches growth");
        check(heap_alloc_calls - allocs_before == expected_allocs(2, 20), "copy allocs");
        for (std::size_t i = 0; i < src.size(); ++i) {
            check(copy[i] == src[i], "copy value");
        }
        check(!copy.uses_inline_storage(), "copy above threshold uses heap");

        SmallVec<std::uint64_t, 4> a;
        a.push_back(7);
        a.push_back(9);
        SmallVec<std::uint64_t, 4> b;
        for (std::uint64_t i = 0; i < 4; ++i) b.push_back(100 + i);
        const unsigned long long allocs_inline = heap_alloc_calls;
        b = a;
        check(heap_alloc_calls == allocs_inline, "inline assignment no alloc");
        check(b.size() == 2 && b[0] == 7 && b[1] == 9, "inline assignment values");
        check(b.uses_inline_storage(), "inline assignment keeps inline storage");
        check(a[0] == 7 && a[1] == 9, "source untouched");
    }
    check(heap_alloc_calls == heap_free_calls, "copy frees every buffer");
    finish_test("copy_semantics", cb, fb);
}

static void test_move_semantics() {
    const int cb = g_checks, fb = g_failures;

    // Heap source: moving steals the buffer pointer, zero allocations.
    reset_heap_counters();
    {
        SmallVec<std::uint64_t, 2> src;
        for (std::uint64_t i = 0; i < 20; ++i) src.push_back(i + 5);
        const unsigned long long allocs_before = heap_alloc_calls;
        SmallVec<std::uint64_t, 2> dst(std::move(src));
        check(heap_alloc_calls == allocs_before, "heap move steals without alloc");
        check(dst.size() == 20, "heap move keeps size");
        check(src.size() == 0, "heap move empties source");
        check(dst.uses_inline_storage() == false, "heap move destination stays heap");
        check(src.uses_inline_storage(), "heap move source resets to inline");
        for (std::size_t i = 0; i < dst.size(); ++i) check(dst[i] == i + 5, "heap move value");
    }
    check(heap_alloc_calls == heap_free_calls, "heap move frees every buffer");

    // Inline source: moving copies the inline elements, still zero allocations.
    reset_heap_counters();
    {
        SmallVec<std::uint64_t, 4> src;
        src.push_back(31);
        src.push_back(32);
        src.push_back(33);
        const unsigned long long allocs_before = heap_alloc_calls;
        SmallVec<std::uint64_t, 4> dst(std::move(src));
        check(heap_alloc_calls == allocs_before, "inline move no alloc");
        check(dst.size() == 3 && dst.uses_inline_storage(), "inline move destination");
        check(src.size() == 0 && src.uses_inline_storage(), "inline move source emptied");
        check(dst[0] == 31 && dst[1] == 32 && dst[2] == 33, "inline move values");
    }
    check(heap_alloc_calls == 0 && heap_free_calls == 0, "inline move no heap traffic");

    // Move assignment over an existing heap destination frees that buffer once.
    reset_heap_counters();
    {
        SmallVec<std::uint64_t, 2> src;
        for (std::uint64_t i = 0; i < 10; ++i) src.push_back(i + 1);
        SmallVec<std::uint64_t, 2> dst;
        for (std::uint64_t i = 0; i < 4; ++i) dst.push_back(50 + i);
        const unsigned long long allocs_before = heap_alloc_calls;
        const unsigned long long frees_before = heap_free_calls;
        dst = std::move(src);
        check(heap_alloc_calls == allocs_before, "move assign no new alloc");
        check(heap_free_calls == frees_before + 1, "move assign frees old destination");
        check(dst.size() == 10 && dst[0] == 1 && dst[9] == 10, "move assign values");
        check(src.size() == 0 && src.uses_inline_storage(), "move assign source reset");
    }
    check(heap_alloc_calls == heap_free_calls, "move assign frees every buffer");

    // Move assignment from an inline source into an inline destination.
    reset_heap_counters();
    {
        SmallVec<std::uint64_t, 4> src;
        src.push_back(4);
        src.push_back(5);
        src.push_back(6);
        SmallVec<std::uint64_t, 4> dst;
        dst.push_back(1);
        dst.push_back(2);
        dst = std::move(src);
        check(heap_alloc_calls == 0 && heap_free_calls == 0, "inline move assign no heap");
        check(dst.size() == 3 && dst[0] == 4 && dst[2] == 6, "inline move assign values");
        check(src.size() == 0 && src.uses_inline_storage(), "inline move assign source");
    }
    finish_test("move_semantics", cb, fb);
}

struct Track {
    static int live;
    int v;

    explicit Track(int x = 0) : v(x) { ++live; }
    Track(const Track& other) : v(other.v) { ++live; }
    Track(Track&& other) noexcept : v(other.v) { ++live; }
    Track& operator=(const Track& other) {
        v = other.v;
        return *this;
    }
    Track& operator=(Track&& other) noexcept {
        v = other.v;
        return *this;
    }
    ~Track() { --live; }
};

int Track::live = 0;

static void test_nontrivial_lifetime() {
    const int cb = g_checks, fb = g_failures;

    reset_heap_counters();
    {
        SmallVec<Track, 2> t;
        t.push_back(Track(11));
        t.push_back(Track(22));
        check(Track::live == 2, "inline Track live count");
        check(heap_alloc_calls == 0, "inline Track no alloc");
        check(t[0].v == 11 && t[1].v == 22, "inline Track values");
    }
    check(Track::live == 0, "inline Track destroyed");
    check(heap_alloc_calls == 0 && heap_free_calls == 0, "inline Track no heap");

    reset_heap_counters();
    {
        SmallVec<Track, 2> t;
        for (int i = 0; i < 7; ++i) t.push_back(Track(i * 2));
        check(Track::live == 7, "grown Track live count");
        check(t.size() == 7 && t[6].v == 12, "grown Track values");
        check(heap_alloc_calls == 2, "grown Track two growth buffers");
        check(heap_free_calls == 1, "grown Track old buffer freed once");
        {
            SmallVec<Track, 2> copy(t);
            check(Track::live == 14, "copy Track live count");
            check(copy.size() == 7 && copy[3].v == 6, "copy Track values");
        }
        check(Track::live == 7, "copy Track destroyed");
    }
    check(Track::live == 0, "grown Track destroyed");
    check(heap_alloc_calls == heap_free_calls, "grown Track frees every buffer");

    reset_heap_counters();
    {
        SmallVec<Track, 4> a;
        for (int i = 0; i < 3; ++i) a.push_back(Track(100 + i));
        SmallVec<Track, 4> b(std::move(a));
        check(Track::live == 3, "inline Track move live count");
        check(a.size() == 0 && b.size() == 3 && b[2].v == 102, "inline Track move state");
        SmallVec<Track, 2> c;
        for (int i = 0; i < 6; ++i) c.push_back(Track(200 + i));
        const int live_before = Track::live;
        SmallVec<Track, 2> d(std::move(c));
        check(Track::live == live_before, "heap Track move preserves live count");
        check(c.size() == 0 && d.size() == 6 && d[5].v == 205, "heap Track move state");
    }
    check(Track::live == 0, "moved Track destroyed");
    check(heap_alloc_calls == heap_free_calls, "moved Track frees every buffer");
    finish_test("nontrivial_lifetime", cb, fb);
}

int main() {
    std::printf("RUN_TESTS small_vec\n");
    test_size_and_layout();
    test_growth_matrix();
    test_copy_semantics();
    test_move_semantics();
    test_nontrivial_lifetime();
    std::printf("TEST_SUMMARY tests=%d passed=%d failed=%d assertions=%d failures=%d\n",
                g_tests, g_passed, g_tests - g_passed, g_checks, g_failures);
    if (g_failures == 0) {
        std::printf("RESULT=PASSED\n");
        return 0;
    }
    std::printf("RESULT=FAILED\n");
    return 1;
}
