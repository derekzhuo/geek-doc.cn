#pragma once

#include <cstddef>
#include <cstdint>

namespace m2d {

using elem_t = std::uint64_t;
constexpr std::size_t kElemBytes = sizeof(elem_t);

// 元素 (r, c) 的确定性取值：行号与列号各乘一个奇数常数再相加。
inline elem_t value_at(int r, int c) {
    return static_cast<elem_t>(r) * 1315423911ULL +
           static_cast<elem_t>(c) * 2654435761ULL +
           0x9E3779B97F4A7C15ULL;
}

// 整矩阵元素和的闭式结果（按 2^64 取模），与存储布局和遍历顺序无关，用作校验和基准。
inline elem_t expected_sum(int rows, int cols) {
    const elem_t R = static_cast<elem_t>(rows);
    const elem_t C = static_cast<elem_t>(cols);
    const elem_t sum_r = R * (R - 1) / 2;
    const elem_t sum_c = C * (C - 1) / 2;
    return C * 1315423911ULL * sum_r +
           R * 2654435761ULL * sum_c +
           R * C * 0x9E3779B97F4A7C15ULL;
}

// 子矩阵视图的元素和：行 r0..r0+rows-1、列 c0..c0+cols-1。
inline elem_t expected_sub_sum(int r0, int rows, int c0, int cols) {
    const elem_t R = static_cast<elem_t>(rows);
    const elem_t C = static_cast<elem_t>(cols);
    const elem_t sum_r = R * (2ULL * static_cast<elem_t>(r0) + R - 1) / 2;
    const elem_t sum_c = C * (2ULL * static_cast<elem_t>(c0) + C - 1) / 2;
    return C * 1315423911ULL * sum_r +
           R * 2654435761ULL * sum_c +
           R * C * 0x9E3779B97F4A7C15ULL;
}

// ===== 单块行主序：元素 (r, c) 位于 p[r * cols + c] =====

// 行优先遍历：外层行、内层列，内层沿连续地址前进。
static inline elem_t sum_flat_rowmajor_storage_row(const elem_t* p, int rows, int cols) {
    elem_t s = 0;
    for (int r = 0; r < rows; ++r) {
        const elem_t* row = p + static_cast<std::size_t>(r) * static_cast<std::size_t>(cols);
        for (int c = 0; c < cols; ++c) s += row[c];
    }
    return s;
}

// 列优先遍历：外层列、内层行，内层每步跨 cols 个元素。
static inline elem_t sum_flat_rowmajor_storage_col(const elem_t* p, int rows, int cols) {
    elem_t s = 0;
    for (int c = 0; c < cols; ++c)
        for (int r = 0; r < rows; ++r)
            s += p[static_cast<std::size_t>(r) * static_cast<std::size_t>(cols) +
                   static_cast<std::size_t>(c)];
    return s;
}

// ===== 单块列主序：元素 (r, c) 位于 p[c * rows + r] =====

// 行优先遍历：内层每步跨 rows 个元素。
static inline elem_t sum_flat_colmajor_storage_row(const elem_t* p, int rows, int cols) {
    elem_t s = 0;
    for (int r = 0; r < rows; ++r)
        for (int c = 0; c < cols; ++c)
            s += p[static_cast<std::size_t>(c) * static_cast<std::size_t>(rows) +
                   static_cast<std::size_t>(r)];
    return s;
}

// 列优先遍历：外层列、内层行，内层沿连续地址前进。
static inline elem_t sum_flat_colmajor_storage_col(const elem_t* p, int rows, int cols) {
    elem_t s = 0;
    for (int c = 0; c < cols; ++c) {
        const elem_t* col = p + static_cast<std::size_t>(c) * static_cast<std::size_t>(rows);
        for (int r = 0; r < rows; ++r) s += col[r];
    }
    return s;
}

// ===== 指针数组（T**）：逐行分配、行块取自连续池、乱序分配共用同一遍历函数 =====

static inline elem_t sum_ptr_rows_row(const elem_t* const* rows, int nrows, int cols) {
    elem_t s = 0;
    for (int r = 0; r < nrows; ++r) {
        const elem_t* row = rows[r];
        for (int c = 0; c < cols; ++c) s += row[c];
    }
    return s;
}

static inline elem_t sum_ptr_rows_col(const elem_t* const* rows, int nrows, int cols) {
    elem_t s = 0;
    for (int c = 0; c < cols; ++c)
        for (int r = 0; r < nrows; ++r)
            s += rows[r][c];
    return s;
}

// ===== 静态二维数组 T a[R][C]：通过数组引用传参，行列维度保留在类型里 =====

template <class T, int R, int C>
static inline T sum_static2d_row(const T (&a)[R][C]) {
    T s = 0;
    for (int r = 0; r < R; ++r)
        for (int c = 0; c < C; ++c) s += a[r][c];
    return s;
}

template <class T, int R, int C>
static inline T sum_static2d_col(const T (&a)[R][C]) {
    T s = 0;
    for (int c = 0; c < C; ++c)
        for (int r = 0; r < R; ++r) s += a[r][c];
    return s;
}

// 形参写成“数组的指针”：第一维已退化为指针，第二维 C 必须由编译期常量携带。
template <class T, int C>
static inline T sum_rows_typed(const T (*a)[C], int rows) {
    T s = 0;
    for (int r = 0; r < rows; ++r)
        for (int c = 0; c < C; ++c) s += a[r][c];
    return s;
}

// 写成 T a[][512] 的形参，第一维长度被忽略，第二维 512 不能省。
static inline elem_t sum_param_rows512(const elem_t a[][512], int rows) {
    elem_t s = 0;
    for (int r = 0; r < rows; ++r)
        for (int c = 0; c < 512; ++c) s += a[r][c];
    return s;
}

// ===== 扁平指针 + 显式行跨度 ld：p[r * ld + c] =====
// ld（leading dimension，行首跨度）描述相邻两行首元素的间隔；
// 当 ld 等于矩阵列数时退化为普通行主序。
static inline elem_t sum_flat_ld(const elem_t* p, int rows, int cols, std::size_t ld) {
    elem_t s = 0;
    for (int r = 0; r < rows; ++r) {
        const elem_t* row = p + static_cast<std::size_t>(r) * ld;
        for (int c = 0; c < cols; ++c) s += row[c];
    }
    return s;
}

}  // namespace m2d
