#pragma once

#include <cstddef>

// 记录一段代码里的堆分配次数、申请字节数与释放次数。
// 只在 alloc_tracking_begin() 与 alloc_tracking_end() 之间统计，单线程使用。
struct AllocCounters {
    std::size_t calls;
    std::size_t bytes;
    std::size_t frees;
};

void alloc_tracking_begin();
AllocCounters alloc_tracking_end();
