#include "alloc_counter.hpp"
#include "matrix_common.hpp"

#include <algorithm>
#include <chrono>
#include <cinttypes>
#include <cstddef>
#include <cstdint>
#include <cstdio>
#include <type_traits>
#include <utility>

namespace {

using m2d::elem_t;

constexpr double kTargetSampleMs = 30.0;
constexpr int kMaxReps = 400;
constexpr int kMaxCombos = 16;

using Clock = std::chrono::steady_clock;

int g_combos = 0;
int g_failures = 0;

// 静态二维数组：行列在编译期确定，存放在静态存储区（BSS），不经过堆分配。
elem_t g_static_512x512[512][512];
elem_t g_static_2048x2048[2048][2048];
elem_t g_static_4096x4096[4096][4096];
elem_t g_static_512x8192[512][8192];
elem_t g_static_8192x512[8192][512];
elem_t g_static_65536x64[65536][64];

// 编译期确认：T** 与指向一维数组的指针 T (*)[C] 互不可转换。
static_assert(!std::is_convertible<elem_t**, elem_t (*)[64]>::value,
              "T** 不能当作 T (*)[C] 传给静态二维数组");
static_assert(!std::is_convertible<elem_t (*)[64], elem_t**>::value,
              "T (*)[C] 不能当作 T** 使用");
static_assert(std::is_same<decltype(g_static_65536x64 + 0), elem_t (*)[64]>::value,
              "T a[R][C] 退化为 T (*)[C]");
static_assert(sizeof(g_static_65536x64) == std::size_t{65536} * 64 * sizeof(elem_t),
              "sizeof 数组给出完整字节数，而不是指针宽度");

struct Shape {
    int rows;
    int cols;
    int rounds;
    const char* name;
};

const Shape kShapes[] = {
    {512, 512, 7, "512x512"},
    {2048, 2048, 7, "2048x2048"},
    {4096, 4096, 5, "4096x4096"},
    {512, 8192, 7, "512x8192"},
    {8192, 512, 7, "8192x512"},
    {65536, 64, 7, "65536x64"},
};

// 对小样本做插入排序。样本只有个位数，手写一段循环，避免标准库对小数组内联后
// 触发 -Werror=array-bounds 的误报。
void sort_small(double* a, int n) {
    for (int i = 1; i < n; ++i) {
        const double key = a[i];
        int j = i - 1;
        while (j >= 0 && a[j] > key) {
            a[j + 1] = a[j];
            --j;
        }
        a[j + 1] = key;
    }
}

std::uint64_t splitmix64(std::uint64_t& x) {
    std::uint64_t z = (x += 0x9E3779B97F4A7C15ULL);
    z = (z ^ (z >> 30)) * 0xBF58476D1CE4E5B9ULL;
    z = (z ^ (z >> 27)) * 0x94D049BB133111EBULL;
    return z ^ (z >> 31);
}

// 固定种子的 Fisher-Yates 洗牌，得到 0..n-1 的排列。
void make_permutation(int n, std::uint64_t seed, int* perm) {
    for (int i = 0; i < n; ++i) perm[i] = i;
    std::uint64_t state = seed;
    for (int i = n - 1; i > 0; --i) {
        const int j = static_cast<int>(splitmix64(state) % static_cast<std::uint64_t>(i + 1));
        std::swap(perm[i], perm[j]);
    }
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

// 遍历上下文：把不同布局统一包装成 elem_t (*)(const void*)。
struct FlatCtx {
    const elem_t* p;
    int rows;
    int cols;
};

struct PtrCtx {
    const elem_t* const* rows;
    int nrows;
    int cols;
};

using TraversalFn = elem_t (*)(const void* ctx);

elem_t fn_flat_row_order(const void* ctx) {
    const FlatCtx* x = static_cast<const FlatCtx*>(ctx);
    return m2d::sum_flat_rowmajor_storage_row(x->p, x->rows, x->cols);
}
elem_t fn_flat_col_order(const void* ctx) {
    const FlatCtx* x = static_cast<const FlatCtx*>(ctx);
    return m2d::sum_flat_rowmajor_storage_col(x->p, x->rows, x->cols);
}
elem_t fn_flatcol_storage_row_order(const void* ctx) {
    const FlatCtx* x = static_cast<const FlatCtx*>(ctx);
    return m2d::sum_flat_colmajor_storage_row(x->p, x->rows, x->cols);
}
elem_t fn_flatcol_storage_col_order(const void* ctx) {
    const FlatCtx* x = static_cast<const FlatCtx*>(ctx);
    return m2d::sum_flat_colmajor_storage_col(x->p, x->rows, x->cols);
}
elem_t fn_ptr_row_order(const void* ctx) {
    const PtrCtx* x = static_cast<const PtrCtx*>(ctx);
    return m2d::sum_ptr_rows_row(x->rows, x->nrows, x->cols);
}
elem_t fn_ptr_col_order(const void* ctx) {
    const PtrCtx* x = static_cast<const PtrCtx*>(ctx);
    return m2d::sum_ptr_rows_col(x->rows, x->nrows, x->cols);
}
template <int R, int C>
elem_t fn_static_row_order(const void* ctx) {
    const auto* ap = static_cast<const elem_t (*)[R][C]>(ctx);
    return m2d::sum_static2d_row(*ap);
}
template <int R, int C>
elem_t fn_static_col_order(const void* ctx) {
    const auto* ap = static_cast<const elem_t (*)[R][C]>(ctx);
    return m2d::sum_static2d_col(*ap);
}

struct Combo {
    const char* layout;
    const char* order;
    TraversalFn fn;
    const void* ctx;
    int reps;
    int warm_ok;
    int verify;
    double samples[8];
    double median_ms;
    double min_ms;
    double max_ms;
    double ns_per_elem;
    double gbps;
    elem_t last_sum;
};

struct ComboTable {
    const Shape* shape;
    elem_t expected;
    Combo combos[kMaxCombos];
    int n;
};

void add_combo(ComboTable& t, const char* layout, const char* order, TraversalFn fn,
               const void* ctx) {
    Combo& c = t.combos[t.n];
    c = Combo{};
    c.layout = layout;
    c.order = order;
    c.fn = fn;
    c.ctx = ctx;
    ++t.n;
}

// 交错测量：先给每个组合热身并校准重复次数，然后按轮次轮转所有组合（奇偶轮反向），
// 让宿主机抖动与频率变化平摊到同一形状的所有组合上，最后取各组合的中位数。
void measure_combos(ComboTable& t) {
    const int n = t.n;
    const int rounds = t.shape->rounds;
    const std::size_t elements =
        static_cast<std::size_t>(t.shape->rows) * static_cast<std::size_t>(t.shape->cols);
    const std::size_t bytes = elements * sizeof(elem_t);

    // 第一遍：热身并估算每个组合的重复次数。
    for (int i = 0; i < n; ++i) {
        Combo& c = t.combos[i];
        const auto t0 = Clock::now();
        const elem_t s = c.fn(c.ctx);
        const auto t1 = Clock::now();
        const double ms = std::chrono::duration<double, std::milli>(t1 - t0).count();
        c.warm_ok = (s == t.expected) ? 1 : 0;
        int reps = 1;
        if (ms > 0.0) {
            double want = kTargetSampleMs / ms;
            if (want > kMaxReps) want = kMaxReps;
            reps = static_cast<int>(want + 0.5);
            if (reps < 1) reps = 1;
        }
        c.reps = reps;
    }

    // 第二遍：对重复次数大于 1 的组合做一组计时，把每轮采样校准到约 30 ms。
    for (int i = 0; i < n; ++i) {
        Combo& c = t.combos[i];
        if (c.reps <= 1) continue;
        const int warm_reps = c.reps;
        elem_t s = 0;
        const auto t0 = Clock::now();
        for (int k = 0; k < warm_reps; ++k) s += c.fn(c.ctx);
        const auto t1 = Clock::now();
        if (s != t.expected * static_cast<elem_t>(warm_reps)) c.warm_ok = 0;
        const double per_pass_ms =
            std::chrono::duration<double, std::milli>(t1 - t0).count() /
            static_cast<double>(warm_reps);
        if (per_pass_ms > 0.0) {
            double want = kTargetSampleMs / per_pass_ms;
            if (want > kMaxReps) want = kMaxReps;
            const int adj = static_cast<int>(want + 0.5);
            if (adj >= 1) c.reps = adj;
        }
    }

    // 交错计时：每个组合每轮测 reps 遍，取平均单遍耗时。
    for (int r = 0; r < rounds; ++r) {
        const bool reverse = (r % 2 == 1);
        for (int k = 0; k < n; ++k) {
            const int i = reverse ? (n - 1 - k) : k;
            Combo& c = t.combos[i];
            const auto t0 = Clock::now();
            elem_t s = 0;
            for (int j = 0; j < c.reps; ++j) s += c.fn(c.ctx);
            const auto t1 = Clock::now();
            c.samples[r] =
                std::chrono::duration<double, std::milli>(t1 - t0).count() /
                static_cast<double>(c.reps);
            c.last_sum = s;
        }
    }

    for (int i = 0; i < n; ++i) {
        Combo& c = t.combos[i];
        double sorted[8];
        for (int r = 0; r < rounds; ++r) sorted[r] = c.samples[r];
        sort_small(sorted, rounds);
        c.median_ms = sorted[rounds / 2];
        c.min_ms = sorted[0];
        c.max_ms = sorted[rounds - 1];
        c.ns_per_elem = c.median_ms * 1.0e6 / static_cast<double>(elements);
        c.gbps = static_cast<double>(bytes) / (c.median_ms * 1.0e6);
        c.verify = (c.warm_ok == 1 &&
                    c.last_sum == t.expected * static_cast<elem_t>(c.reps))
                       ? 1
                       : 0;
        ++g_combos;
        if (!c.verify) ++g_failures;
        std::printf(
            "BENCH shape=%s layout=%s order=%s elements=%zu bytes=%zu rounds=%d reps=%d "
            "median_ms=%.4f min_ms=%.4f max_ms=%.4f ns_per_elem=%.4f gbps=%.3f "
            "checksum=%" PRIu64 " verify=%d\n",
            t.shape->name, c.layout, c.order, elements, bytes, rounds, c.reps, c.median_ms,
            c.min_ms, c.max_ms, c.ns_per_elem, c.gbps, c.last_sum, c.verify);
    }
}

void print_row_steps(const char* shape, const char* layout, elem_t* const* rows, int R, int C) {
    if (R < 2) return;
    const int steps = R - 1;
    const long long row_bytes =
        static_cast<long long>(C) * static_cast<long long>(sizeof(elem_t));
    long long* deltas = new long long[static_cast<std::size_t>(steps)];
    long long ascending = 0;
    long long contiguous = 0;
    for (int r = 0; r < steps; ++r) {
        const long long d =
            reinterpret_cast<const char*>(rows[r + 1]) - reinterpret_cast<const char*>(rows[r]);
        deltas[r] = d;
        if (d > 0) ++ascending;
        if (d == row_bytes) ++contiguous;
    }
    std::sort(deltas, deltas + steps);
    std::printf(
        "ADDR shape=%s layout=%s row_steps=%d row_bytes=%lld step_min=%lld step_median=%lld "
        "step_max=%lld ascending_steps=%lld contiguous_steps=%lld\n",
        shape, layout, steps, row_bytes, deltas[0], deltas[steps / 2], deltas[steps - 1],
        ascending, contiguous);
    delete[] deltas;
}

struct PtrMatrix {
    elem_t** rows = nullptr;
    elem_t* pool = nullptr;
    int rows_n = 0;
    int cols = 0;
};

enum class PtrMode { Inorder, Pool, Shuffled };

const char* ptr_layout_name(PtrMode mode) {
    switch (mode) {
        case PtrMode::Inorder: return "ptr_inorder";
        case PtrMode::Pool: return "ptr_pool";
        case PtrMode::Shuffled: return "ptr_shuffled";
    }
    return "?";
}

PtrMatrix build_ptr(const Shape& sh, PtrMode mode, const int* perm) {
    const int R = sh.rows;
    const int C = sh.cols;
    const std::size_t n = static_cast<std::size_t>(R) * static_cast<std::size_t>(C);
    const std::size_t payload = n * sizeof(elem_t);
    const std::size_t ptr_bytes = static_cast<std::size_t>(R) * sizeof(elem_t*);
    const char* lname = ptr_layout_name(mode);

    PtrMatrix m;
    m.rows_n = R;
    m.cols = C;

    alloc_tracking_begin();
    m.rows = new elem_t*[R];
    if (mode == PtrMode::Pool) {
        m.pool = new elem_t[n];
        for (int r = 0; r < R; ++r)
            m.rows[r] = m.pool + static_cast<std::size_t>(r) * static_cast<std::size_t>(C);
    } else if (mode == PtrMode::Inorder) {
        for (int r = 0; r < R; ++r) m.rows[r] = new elem_t[C];
    } else {
        // 按排列顺序逐行申请：perm[k] 是第 k 次申请对应的逻辑行号。
        for (int k = 0; k < R; ++k) {
            const int r = perm[k];
            m.rows[r] = new elem_t[C];
        }
    }
    const AllocCounters ac = alloc_tracking_end();

    for (int r = 0; r < R; ++r) {
        elem_t* row = m.rows[r];
        for (int c = 0; c < C; ++c) row[c] = m2d::value_at(r, c);
    }

    const std::size_t expect_calls =
        (mode == PtrMode::Pool) ? 2 : static_cast<std::size_t>(R) + 1;
    const std::size_t expect_bytes = payload + ptr_bytes;
    const int alloc_ok =
        (ac.calls == expect_calls && ac.bytes == expect_bytes && ac.frees == 0) ? 1 : 0;
    if (!alloc_ok) ++g_failures;
    std::printf(
        "ALLOC shape=%s layout=%s alloc_calls=%zu alloc_bytes=%zu payload_bytes=%zu "
        "ptr_array_bytes=%zu verify=%d\n",
        sh.name, lname, ac.calls, ac.bytes, payload, ptr_bytes, alloc_ok);

    print_row_steps(sh.name, lname, m.rows, R, C);
    return m;
}

void destroy_ptr(PtrMatrix& m) {
    if (m.pool != nullptr) {
        delete[] m.pool;
    } else {
        for (int r = 0; r < m.rows_n; ++r) delete[] m.rows[r];
    }
    delete[] m.rows;
    m.rows = nullptr;
    m.pool = nullptr;
}

// 保存一个形状的全部布局上下文，计时结束后统一释放。
struct ShapeArena {
    FlatCtx flat_row{};
    FlatCtx flat_col{};
    PtrCtx ptr_ctx[3]{};
    elem_t* flat_row_data = nullptr;
    elem_t* flat_col_data = nullptr;
    PtrMatrix ptrs[3];
    int nptrs = 0;
};

template <int R, int C>
void add_static_combos(ComboTable& t, elem_t (&a)[R][C], const Shape& sh, const char* lname) {
    fill_static(a);
    const std::size_t payload =
        static_cast<std::size_t>(R) * static_cast<std::size_t>(C) * sizeof(elem_t);
    std::printf(
        "ALLOC shape=%s layout=%s alloc_calls=0 alloc_bytes=0 payload_bytes=%zu "
        "ptr_array_bytes=0 verify=1 note=static_bss\n",
        sh.name, lname, payload);
    add_combo(t, lname, "row_major", fn_static_row_order<R, C>, &a);
    add_combo(t, lname, "column_major", fn_static_col_order<R, C>, &a);
}

void run_shape(const Shape& sh) {
    const int R = sh.rows;
    const int C = sh.cols;
    const std::size_t n = static_cast<std::size_t>(R) * static_cast<std::size_t>(C);
    const std::size_t payload = n * sizeof(elem_t);
    std::printf("SHAPE name=%s rows=%d cols=%d elements=%zu bytes=%zu row_bytes=%zu\n", sh.name,
                R, C, n, payload, static_cast<std::size_t>(C) * sizeof(elem_t));

    ShapeArena arena;
    ComboTable table;
    table.shape = &sh;
    table.expected = m2d::expected_sum(R, C);
    table.n = 0;

    // 静态二维数组
    if (R == 512 && C == 512) {
        add_static_combos<512, 512>(table, g_static_512x512, sh, "static2d");
    } else if (R == 2048 && C == 2048) {
        add_static_combos<2048, 2048>(table, g_static_2048x2048, sh, "static2d");
    } else if (R == 4096 && C == 4096) {
        add_static_combos<4096, 4096>(table, g_static_4096x4096, sh, "static2d");
    } else if (R == 512 && C == 8192) {
        add_static_combos<512, 8192>(table, g_static_512x8192, sh, "static2d");
    } else if (R == 8192 && C == 512) {
        add_static_combos<8192, 512>(table, g_static_8192x512, sh, "static2d");
    } else if (R == 65536 && C == 64) {
        add_static_combos<65536, 64>(table, g_static_65536x64, sh, "static2d");
    }

    // 指针数组三种分配方式：按逻辑行顺序逐行分配、整块池 + 指针数组、按固定排列逐行分配。
    int* perm = new int[R];
    {
        const std::uint64_t seed = 0x2D2D2D1800000000ULL ^
                                   (static_cast<std::uint64_t>(R) << 16) ^
                                   static_cast<std::uint64_t>(C);
        make_permutation(R, seed, perm);
    }
    arena.ptrs[0] = build_ptr(sh, PtrMode::Inorder, nullptr);
    arena.ptrs[1] = build_ptr(sh, PtrMode::Pool, nullptr);
    arena.ptrs[2] = build_ptr(sh, PtrMode::Shuffled, perm);
    delete[] perm;
    arena.nptrs = 3;

    for (int i = 0; i < 3; ++i) {
        arena.ptr_ctx[i] =
            PtrCtx{arena.ptrs[i].rows, arena.ptrs[i].rows_n, arena.ptrs[i].cols};
        const char* lname = ptr_layout_name(static_cast<PtrMode>(i));
        add_combo(table, lname, "row_major", fn_ptr_row_order, &arena.ptr_ctx[i]);
        add_combo(table, lname, "column_major", fn_ptr_col_order, &arena.ptr_ctx[i]);
    }

    // 单块行主序
    {
        alloc_tracking_begin();
        arena.flat_row_data = new elem_t[n];
        const AllocCounters ac = alloc_tracking_end();
        fill_flat_row(arena.flat_row_data, R, C);
        const int alloc_ok = (ac.calls == 1 && ac.bytes == payload && ac.frees == 0) ? 1 : 0;
        if (!alloc_ok) ++g_failures;
        std::printf(
            "ALLOC shape=%s layout=flat_row alloc_calls=%zu alloc_bytes=%zu payload_bytes=%zu "
            "ptr_array_bytes=0 verify=%d\n",
            sh.name, ac.calls, ac.bytes, payload, alloc_ok);
        arena.flat_row = FlatCtx{arena.flat_row_data, R, C};
        add_combo(table, "flat_row", "row_major", fn_flat_row_order, &arena.flat_row);
        add_combo(table, "flat_row", "column_major", fn_flat_col_order, &arena.flat_row);
    }

    // 单块列主序
    {
        alloc_tracking_begin();
        arena.flat_col_data = new elem_t[n];
        const AllocCounters ac = alloc_tracking_end();
        fill_flat_col(arena.flat_col_data, R, C);
        const int alloc_ok = (ac.calls == 1 && ac.bytes == payload && ac.frees == 0) ? 1 : 0;
        if (!alloc_ok) ++g_failures;
        std::printf(
            "ALLOC shape=%s layout=flat_col alloc_calls=%zu alloc_bytes=%zu payload_bytes=%zu "
            "ptr_array_bytes=0 verify=%d\n",
            sh.name, ac.calls, ac.bytes, payload, alloc_ok);
        arena.flat_col = FlatCtx{arena.flat_col_data, R, C};
        add_combo(table, "flat_col", "row_major", fn_flatcol_storage_row_order, &arena.flat_col);
        add_combo(table, "flat_col", "column_major", fn_flatcol_storage_col_order,
                  &arena.flat_col);
    }

    measure_combos(table);

    delete[] arena.flat_row_data;
    delete[] arena.flat_col_data;
    for (int i = 0; i < arena.nptrs; ++i) destroy_ptr(arena.ptrs[i]);
}

// 同一块静态二维数组、同一份数据，对照编译期常量步长与运行期步长的列优先遍历，
// 用来区分“静态数组编译期已知列宽”的代码生成影响与内存布局差异。
void codegen_probe() {
    const int R = 2048;
    const int C = 2048;
    elem_t (&a)[R][C] = g_static_2048x2048;
    fill_static(a);
    const elem_t expected = m2d::expected_sum(R, C);
    const elem_t* base = &a[0][0];

    const char* names[2] = {"const_stride_C", "runtime_stride"};
    for (int k = 0; k < 2; ++k) {
        double samples[7];
        elem_t sum = 0;
        for (int r = 0; r < 7; ++r) {
            const auto t0 = Clock::now();
            sum = (k == 0) ? m2d::sum_static2d_col(a)
                           : m2d::sum_flat_rowmajor_storage_col(base, R, C);
            const auto t1 = Clock::now();
            samples[r] = std::chrono::duration<double, std::milli>(t1 - t0).count();
        }
        sort_small(samples, 7);
        const int verify = (sum == expected) ? 1 : 0;
        if (!verify) ++g_failures;
        std::printf(
            "CODEGEN shape=2048x2048 same_buffer=static2d_2048x2048 loop=%s stride=%s "
            "rounds=7 median_ms=%.4f min_ms=%.4f max_ms=%.4f checksum=%" PRIu64 " verify=%d\n",
            names[k], (k == 0) ? "compile_time_2048" : "runtime_cols", samples[3], samples[0],
            samples[6], sum, verify);
    }
}

template <class T, int R, int C>
void probe_array(const char* label, const T (&a)[R][C]) {
    std::printf(
        "SIG_ARRAY label=%s rows=%d cols=%d sizeof_ref_bytes=%zu row_pointer_bytes=%zu "
        "first_row_bytes=%zu\n",
        label, R, C, sizeof(a), sizeof(&a[0]), sizeof(a[0]));
}

void record_sig(const char* name, bool ok) {
    if (!ok) ++g_failures;
    std::printf("SIG_CHECK name=%s ok=%d\n", name, ok ? 1 : 0);
}

void print_signature_probes() {
    const elem_t E512 = m2d::expected_sum(512, 512);
    probe_array("static2d_512x512", g_static_512x512);
    record_sig("sizeof_static_512x512_is_2097152",
               sizeof(g_static_512x512) == std::size_t{512} * 512 * sizeof(elem_t));
    record_sig("sizeof_row_pointer_is_8", sizeof(&g_static_512x512[0]) == 8);

    // 形参为 const T (*a)[C]，C 由实参的数组类型推导出来；rows 仍需单独传入。
    const elem_t typed_sum = m2d::sum_rows_typed(g_static_512x512, 512);
    record_sig("typed_rows_const_ptr_to_array", typed_sum == E512);

    // 形参写成 T a[][512]：第一维不写长度，第二维必须写明。
    const elem_t decayed_sum = m2d::sum_param_rows512(g_static_512x512, 512);
    record_sig("param_second_dim_declared", decayed_sum == E512);

    // 静态二维数组原地建指针数组视图再按 T** 遍历，不复制元素。
    const elem_t* row_ptrs[512];
    for (int r = 0; r < 512; ++r) row_ptrs[r] = g_static_512x512[r];
    const elem_t view_sum = m2d::sum_ptr_rows_row(row_ptrs, 512, 512);
    record_sig("static2d_to_row_pointer_view", view_sum == E512);

    // 子矩阵视图：同一份 1024x1024 行主序数据，不同 ld 与起点。
    const int W = 1024;
    elem_t* base = new elem_t[static_cast<std::size_t>(W) * static_cast<std::size_t>(W)];
    fill_flat_row(base, W, W);

    const elem_t got_ok = m2d::sum_flat_ld(base, 512, 512, static_cast<std::size_t>(W));
    const elem_t exp_ok = m2d::expected_sub_sum(0, 512, 0, 512);
    record_sig("submatrix_ld_1024_top_left_512x512", got_ok == exp_ok);

    const elem_t got_bad = m2d::sum_flat_ld(base, 512, 512, 512);
    const elem_t exp_prefix = m2d::expected_sub_sum(0, 256, 0, 1024);
    record_sig("submatrix_wrong_ld_512_differs", got_bad != exp_ok);
    record_sig("submatrix_wrong_ld_512_reads_first_256_rows", got_bad == exp_prefix);

    const elem_t got_off =
        m2d::sum_flat_ld(base + 128 * W + 192, 512, 512, static_cast<std::size_t>(W));
    const elem_t exp_off = m2d::expected_sub_sum(128, 512, 192, 512);
    record_sig("submatrix_ld_1024_offset_128_192", got_off == exp_off);
    delete[] base;

    std::printf(
        "SIG_TRAITS Tpp_to_row_pointer=%d row_pointer_to_Tpp=%d array_decays_to_row_pointer=%d\n",
        static_cast<int>(std::is_convertible<elem_t**, elem_t (*)[64]>::value),
        static_cast<int>(std::is_convertible<elem_t (*)[64], elem_t**>::value),
        static_cast<int>(std::is_same<decltype(g_static_65536x64 + 0), elem_t (*)[64]>::value));
}

}  // namespace

int main() {
    const int nshapes = static_cast<int>(sizeof(kShapes) / sizeof(kShapes[0]));
    std::printf(
        "BENCH_CONFIG element=uint64_t elem_bytes=8 shapes=%d layouts=6 orders=2 "
        "rounds=7 (4096x4096: 5) target_sample_ms=30 max_reps=400 interleaved=1\n",
        nshapes);
    for (int i = 0; i < nshapes; ++i) run_shape(kShapes[i]);
    codegen_probe();
    print_signature_probes();
    const int expected_combos = nshapes * 6 * 2;
    const int ok = (g_combos == expected_combos && g_failures == 0) ? 1 : 0;
    std::printf("BENCH_SUMMARY combos=%d expected=%d failures=%d verify=%d\n", g_combos,
                expected_combos, g_failures, ok);
    std::printf("BENCH_DONE\n");
    return ok ? 0 : 1;
}
