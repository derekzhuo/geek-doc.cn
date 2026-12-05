// DPI-C 参考模型：逐笔接口与批量接口共享同一套检查逻辑，
// 唯一差异是跨语言边界的调用次数（calls 计数）。
#include <cstdint>
#include <svdpi.h>

namespace {
uint64_t rng_state = 20261206u;
uint64_t checksum = 0xcbf29ce484222325ULL;  // FNV-1a 初值
long     dpi_calls = 0;
long     items = 0;
long     mismatches = 0;
int      first_bad_id = -1;
int      inject_id = -1;

uint32_t xorshift32(uint32_t x) {
    x ^= x << 13;
    x ^= x >> 17;
    x ^= x << 5;
    return x;
}

void check_one(int id, uint32_t data) {
    // 与 SV 侧同种子、同推进顺序的期望值
    rng_state = xorshift32(static_cast<uint32_t>(rng_state));
    uint32_t expected = static_cast<uint32_t>(rng_state);
    if (data != expected) {
        ++mismatches;
        if (first_bad_id < 0) first_bad_id = id;
    }
    checksum ^= static_cast<uint64_t>(id) & 0xffffffffULL;
    checksum *= 0x100000001b3ULL;
    checksum ^= static_cast<uint64_t>(data);
    checksum *= 0x100000001b3ULL;
    ++items;
}
}  // namespace

extern "C" void dpi_set_inject(int id) { inject_id = id; }

extern "C" void dpi_per_item(int item_id, int data) {
    ++dpi_calls;
    check_one(item_id, static_cast<uint32_t>(data));
}

extern "C" void dpi_score_block(int n,
                                 const svOpenArrayHandle ids,
                                 const svOpenArrayHandle vals) {
    ++dpi_calls;
    const int* idp = static_cast<const int*>(svGetArrElemPtr1(ids, 0));
    const int* vp  = static_cast<const int*>(svGetArrElemPtr1(vals, 0));
    for (int i = 0; i < n; ++i) check_one(idp[i], static_cast<uint32_t>(vp[i]));
}

extern "C" long long dpi_get_checksum()   { return static_cast<long long>(checksum); }
extern "C" int       dpi_get_calls()      { return static_cast<int>(dpi_calls); }
extern "C" int       dpi_get_items()      { return static_cast<int>(items); }
extern "C" int       dpi_get_mismatches() { return static_cast<int>(mismatches); }
extern "C" int       dpi_get_first_bad()  { return first_bad_id; }
extern "C" int       dpi_get_inject()     { return inject_id; }
