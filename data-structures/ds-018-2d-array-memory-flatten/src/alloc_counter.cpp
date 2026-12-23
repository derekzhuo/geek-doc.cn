#include "alloc_counter.hpp"

#include <cstdlib>
#include <new>

namespace {
bool g_track = false;
std::size_t g_calls = 0;
std::size_t g_bytes = 0;
std::size_t g_frees = 0;
}  // namespace

// 替换全局 operator new / delete，用于核对每种内存布局的分配次数与申请字节数。
// 默认的 operator new[] / delete[] 会转发到这里，因此每次数组分配只计一次。
void* operator new(std::size_t n) {
    if (g_track) {
        ++g_calls;
        g_bytes += n;
    }
    void* p = std::malloc(n == 0 ? 1 : n);
    if (p == nullptr) throw std::bad_alloc();
    return p;
}

void operator delete(void* p) noexcept {
    if (p == nullptr) return;
    if (g_track) ++g_frees;
    std::free(p);
}

void operator delete(void* p, std::size_t) noexcept {
    if (p == nullptr) return;
    if (g_track) ++g_frees;
    std::free(p);
}

void alloc_tracking_begin() {
    g_track = true;
    g_calls = 0;
    g_bytes = 0;
    g_frees = 0;
}

AllocCounters alloc_tracking_end() {
    g_track = false;
    return AllocCounters{g_calls, g_bytes, g_frees};
}
