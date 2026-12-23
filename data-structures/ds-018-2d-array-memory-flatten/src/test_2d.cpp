#include "alloc_counter.hpp"
#include "matrix_common.hpp"

#include <cstddef>
#include <cstdint>
#include <cstdio>
#include <type_traits>

namespace {

using m2d::elem_t;

struct Stat {
    int assertions;
    int failures;
};

Stat g_stat{0, 0};
void* volatile g_sink = nullptr;
int g_tests = 0;
int g_passed = 0;
int g_total_assertions = 0;
int g_total_failures = 0;

void check(bool cond, const char* what) {
    ++g_stat.assertions;
    if (!cond) {
        ++g_stat.failures;
        std::printf("FAIL %s\n", what);
    }
}

template <class Fn>
void run_test(const char* name, Fn fn) {
    g_stat = Stat{0, 0};
    fn();
    ++g_tests;
    if (g_stat.failures == 0) ++g_passed;
    g_total_assertions += g_stat.assertions;
    g_total_failures += g_stat.failures;
    std::printf("[%s] %s assertions=%d failures=%d\n",
                g_stat.failures == 0 ? "PASS" : "FAIL", name, g_stat.assertions,
                g_stat.failures);
}

void fill_flat_row(elem_t* p, int rows, int cols) {
    for (int r = 0; r < rows; ++r) {
        elem_t* row = p + static_cast<std::size_t>(r) * static_cast<std::size_t>(cols);
        for (int c = 0; c < cols; ++c) row[c] = m2d::value_at(r, c);
    }
}

void fill_flat_col(elem_t* p, int rows, int cols) {
    for (int c = 0; c < cols; ++c) {
        elem_t* col = p + static_cast<std::size_t>(c) * static_cast<std::size_t>(rows);
        for (int r = 0; r < rows; ++r) col[r] = m2d::value_at(r, c);
    }
}

template <int R, int C>
void fill_static(elem_t (&a)[R][C]) {
    for (int r = 0; r < R; ++r)
        for (int c = 0; c < C; ++c) a[r][c] = m2d::value_at(r, c);
}

enum class PtrMode { Inorder, Pool, Shuffled };

std::uint64_t splitmix64(std::uint64_t& x) {
    std::uint64_t z = (x += 0x9E3779B97F4A7C15ULL);
    z = (z ^ (z >> 30)) * 0xBF58476D1CE4E5B9ULL;
    z = (z ^ (z >> 27)) * 0x94D049BB133111EBULL;
    return z ^ (z >> 31);
}

void make_permutation(int n, std::uint64_t seed, int* perm) {
    for (int i = 0; i < n; ++i) perm[i] = i;
    std::uint64_t state = seed;
    for (int i = n - 1; i > 0; --i) {
        const int j = static_cast<int>(splitmix64(state) % static_cast<std::uint64_t>(i + 1));
        const int t = perm[i];
        perm[i] = perm[j];
        perm[j] = t;
    }
}

struct PtrMatrix {
    elem_t** rows = nullptr;
    elem_t* pool = nullptr;
    int R = 0;
    int C = 0;
};

// perm 仅在 Shuffled 模式使用，由调用方提供（避免把排列构造混入分配计数）。
PtrMatrix build_ptr(int R, int C, PtrMode mode, const int* perm) {
    PtrMatrix m;
    m.R = R;
    m.C = C;
    m.rows = new elem_t*[static_cast<std::size_t>(R)];
    if (mode == PtrMode::Pool) {
        m.pool = new elem_t[static_cast<std::size_t>(R) * static_cast<std::size_t>(C)];
        for (int r = 0; r < R; ++r)
            m.rows[r] = m.pool + static_cast<std::size_t>(r) * static_cast<std::size_t>(C);
    } else if (mode == PtrMode::Inorder) {
        for (int r = 0; r < R; ++r) m.rows[r] = new elem_t[C];
    } else {
        for (int k = 0; k < R; ++k) {
            const int r = perm[k];
            m.rows[r] = new elem_t[C];
        }
    }
    for (int r = 0; r < R; ++r)
        for (int c = 0; c < C; ++c) m.rows[r][c] = m2d::value_at(r, c);
    return m;
}

void destroy_ptr(PtrMatrix& m) {
    if (m.pool != nullptr) {
        delete[] m.pool;
    } else {
        for (int r = 0; r < m.R; ++r) delete[] m.rows[r];
    }
    delete[] m.rows;
    m.rows = nullptr;
    m.pool = nullptr;
}

elem_t g_t16[16][16];
elem_t g_t33[33][17];

void test_small_layouts() {
    const int shapes[][2] = {
        {1, 1}, {1, 7}, {7, 1}, {8, 8}, {4, 16}, {16, 4}, {33, 17}, {64, 64},
    };
    for (const auto& sh : shapes) {
        const int R = sh[0];
        const int C = sh[1];
        const std::size_t n = static_cast<std::size_t>(R) * static_cast<std::size_t>(C);
        const elem_t exp = m2d::expected_sum(R, C);

        elem_t* fr = new elem_t[n];
        fill_flat_row(fr, R, C);
        check(m2d::sum_flat_rowmajor_storage_row(fr, R, C) == exp, "flat_row row order");
        check(m2d::sum_flat_rowmajor_storage_col(fr, R, C) == exp, "flat_row col order");
        check(m2d::sum_flat_ld(fr, R, C, static_cast<std::size_t>(C)) == exp,
              "flat_ld equals cols");
        delete[] fr;

        elem_t* fc = new elem_t[n];
        fill_flat_col(fc, R, C);
        check(m2d::sum_flat_colmajor_storage_row(fc, R, C) == exp, "flat_col row order");
        check(m2d::sum_flat_colmajor_storage_col(fc, R, C) == exp, "flat_col col order");
        delete[] fc;

        PtrMatrix a = build_ptr(R, C, PtrMode::Inorder, nullptr);
        check(m2d::sum_ptr_rows_row(a.rows, R, C) == exp, "ptr_inorder row order");
        check(m2d::sum_ptr_rows_col(a.rows, R, C) == exp, "ptr_inorder col order");
        destroy_ptr(a);

        PtrMatrix b = build_ptr(R, C, PtrMode::Pool, nullptr);
        check(m2d::sum_ptr_rows_row(b.rows, R, C) == exp, "ptr_pool row order");
        check(m2d::sum_ptr_rows_col(b.rows, R, C) == exp, "ptr_pool col order");
        destroy_ptr(b);

        int perm[64];
        make_permutation(R,
                         0x3333ULL ^ (static_cast<std::uint64_t>(R) << 16) ^
                             static_cast<std::uint64_t>(C),
                         perm);
        PtrMatrix c = build_ptr(R, C, PtrMode::Shuffled, perm);
        check(m2d::sum_ptr_rows_row(c.rows, R, C) == exp, "ptr_shuffled row order");
        check(m2d::sum_ptr_rows_col(c.rows, R, C) == exp, "ptr_shuffled col order");
        destroy_ptr(c);
    }
}

void test_small_static() {
    const elem_t exp16 = m2d::expected_sum(16, 16);
    fill_static(g_t16);
    check(m2d::sum_static2d_row(g_t16) == exp16, "static16 row order");
    check(m2d::sum_static2d_col(g_t16) == exp16, "static16 col order");
    check(m2d::sum_rows_typed(g_t16, 16) == exp16, "static16 typed rows");

    const elem_t exp33 = m2d::expected_sum(33, 17);
    fill_static(g_t33);
    check(m2d::sum_static2d_row(g_t33) == exp33, "static33x17 row order");
    check(m2d::sum_static2d_col(g_t33) == exp33, "static33x17 col order");
    check(m2d::sum_rows_typed(g_t33, 33) == exp33, "static33x17 typed rows");
    check(sizeof(g_t33) == std::size_t{33} * 17 * sizeof(elem_t), "sizeof static33x17");
}

void test_submatrix_view() {
    const int W = 64;
    elem_t* base = new elem_t[static_cast<std::size_t>(W) * static_cast<std::size_t>(W)];
    fill_flat_row(base, W, W);

    struct Sub {
        int r0;
        int c0;
        int rows;
        int cols;
    };
    const Sub cases[] = {
        {0, 0, 1, 1},     {0, 0, 8, 8},     {5, 11, 13, 17}, {0, 0, 64, 64},
        {10, 0, 20, 64},  {0, 23, 64, 41},  {63, 63, 1, 1},
    };
    for (const Sub& s : cases) {
        const elem_t* start = base + static_cast<std::size_t>(s.r0) * static_cast<std::size_t>(W) +
                              static_cast<std::size_t>(s.c0);
        const elem_t got = m2d::sum_flat_ld(start, s.rows, s.cols, static_cast<std::size_t>(W));
        const elem_t exp = m2d::expected_sub_sum(s.r0, s.rows, s.c0, s.cols);
        check(got == exp, "submatrix ld equals W");
    }

    // 把 ld 误写成视图列数 8：实际读的是前 8 个“假想行”，共 64 个连续元素，即源矩阵第一行。
    const elem_t got_bad = m2d::sum_flat_ld(base, 8, 8, 8);
    const elem_t exp_prefix = m2d::expected_sub_sum(0, 1, 0, 64);
    const elem_t exp_wanted = m2d::expected_sub_sum(0, 8, 0, 8);
    check(got_bad == exp_prefix, "wrong ld reads first 64 linear elements");
    check(got_bad != exp_wanted, "wrong ld differs from top-left 8x8");

    delete[] base;
}

void test_signature_and_view() {
    const elem_t exp33 = m2d::expected_sum(33, 17);
    const elem_t* rows[33];
    for (int r = 0; r < 33; ++r) rows[r] = g_t33[r];
    check(m2d::sum_ptr_rows_row(rows, 33, 17) == exp33, "static33 to T** view row order");
    check(m2d::sum_ptr_rows_col(rows, 33, 17) == exp33, "static33 to T** view col order");

    static_assert(!std::is_convertible<elem_t**, elem_t (*)[17]>::value,
                  "T** 不能转换为 T (*)[C]");
    static_assert(!std::is_convertible<elem_t (*)[17], elem_t**>::value,
                  "T (*)[C] 不能转换为 T**");
    static_assert(std::is_same<decltype(g_t33 + 0), elem_t (*)[17]>::value,
                  "数组退化为 T (*)[C]");
    check(std::is_same<decltype(g_t33 + 0), elem_t (*)[17]>::value, "decay type check");
    check(sizeof(g_t33) == std::size_t{33} * 17 * sizeof(elem_t),
          "sizeof array is full bytes");
    check(sizeof(&g_t33[0]) == sizeof(void*), "row pointer width");
}

void test_allocation_counts() {
    const int R = 32;
    const int C = 16;
    const std::size_t n = static_cast<std::size_t>(R) * static_cast<std::size_t>(C);
    const std::size_t payload = n * sizeof(elem_t);

#if defined(__SANITIZE_ADDRESS__)
    // ASan 会截获全局 operator new / delete，替换的计数钩子收不到调用；
    // 这一模式下只核对静态数组体积与一次真实分配，分配次数在普通构建里核对。
    static elem_t probe_static[32][16];
    check(sizeof(probe_static) == payload, "static sizeof equals payload (sanitize)");
    elem_t* data = new elem_t[n];
    data[0] = m2d::value_at(0, 0);
    check(data[0] == m2d::value_at(0, 0), "heap element store (sanitize)");
    delete[] data;
#else
    const std::size_t ptr_bytes = static_cast<std::size_t>(R) * sizeof(elem_t*);
    {
        alloc_tracking_begin();
        elem_t* data = new elem_t[n];
        g_sink = data;  // 防止编译器把成对的 new/delete 优化掉
        const AllocCounters ac = alloc_tracking_end();
        check(ac.calls == 1, "flat alloc calls");
        check(ac.bytes == payload, "flat alloc bytes");
        check(ac.frees == 0, "flat alloc frees");
        delete[] data;
    }
    {
        alloc_tracking_begin();
        PtrMatrix m = build_ptr(R, C, PtrMode::Inorder, nullptr);
        g_sink = m.rows;
        const AllocCounters ac = alloc_tracking_end();
        check(ac.calls == static_cast<std::size_t>(R) + 1, "ptr_inorder alloc calls");
        check(ac.bytes == payload + ptr_bytes, "ptr_inorder alloc bytes");
        check(ac.frees == 0, "ptr_inorder alloc frees");
        destroy_ptr(m);
    }
    {
        alloc_tracking_begin();
        PtrMatrix m = build_ptr(R, C, PtrMode::Pool, nullptr);
        g_sink = m.rows;
        const AllocCounters ac = alloc_tracking_end();
        check(ac.calls == 2, "ptr_pool alloc calls");
        check(ac.bytes == payload + ptr_bytes, "ptr_pool alloc bytes");
        check(ac.frees == 0, "ptr_pool alloc frees");
        destroy_ptr(m);
    }
    {
        int perm[32];
        make_permutation(R, 0x3ULL, perm);
        alloc_tracking_begin();
        PtrMatrix m = build_ptr(R, C, PtrMode::Shuffled, perm);
        g_sink = m.rows;
        const AllocCounters ac = alloc_tracking_end();
        check(ac.calls == static_cast<std::size_t>(R) + 1, "ptr_shuffled alloc calls");
        check(ac.bytes == payload + ptr_bytes, "ptr_shuffled alloc bytes");
        check(ac.frees == 0, "ptr_shuffled alloc frees");
        destroy_ptr(m);
    }
    // 静态数组的 sizeof 是完整字节数；它位于静态存储区，不产生堆分配。
    static elem_t probe_static[32][16];
    check(sizeof(probe_static) == payload, "static sizeof equals payload");
#endif
}

}  // namespace

int main() {
    std::printf("RUN_TESTS matrix_2d\n");
    run_test("small_layouts", test_small_layouts);
    run_test("small_static", test_small_static);
    run_test("submatrix_view", test_submatrix_view);
    run_test("signature_and_view", test_signature_and_view);
    run_test("allocation_counts", test_allocation_counts);
    std::printf("TEST_SUMMARY tests=%d passed=%d failed=%d assertions=%d failures=%d\n",
                g_tests, g_passed, g_tests - g_passed, g_total_assertions, g_total_failures);
    const bool ok = (g_passed == g_tests && g_total_failures == 0);
    std::printf("RESULT=%s\n", ok ? "PASSED" : "FAILED");
    return ok ? 0 : 1;
}
