#ifndef STIM_HPP
#define STIM_HPP
#include <cstdint>
#include <cstdio>
#include <string>

// 确定性 xorshift32 激励源：三个 testbench 共用同一条激励序列，
// 每个激励模式保持 N 拍，保证打拍拆环版本有时间收敛到同一不动点。
struct Stim {
    uint32_t seed;
    int n;
    int cycle = 0;
    uint32_t req = 0;
    uint32_t pri = 0;
    bool worst;
    bool worstCycle = false;

    Stim(uint32_t s, int width, int mode = 0)
        : seed(s), n(width), worst(mode == 1), worstCycle(mode == 2) {
        advance(0);
    }

    static uint32_t xorshift32(uint32_t x) {
        x ^= x << 13;
        x ^= x >> 17;
        x ^= x << 5;
        return x;
    }

    void advance(int cycle_) {
        cycle = cycle_;
        int window = cycle_ / n;
        uint32_t mask = (n >= 32) ? 0xffffffffu : ((1u << n) - 1u);
        if (worstCycle) {
            // 每拍换一个单请求节点：每次 eval 都要重新传播，最坏收敛模式
            req = (1u << (cycle_ % n)) & mask;
            pri = (0x9e3779b9u * (uint32_t)(cycle_ + 1)) & mask;
            if (pri == 0u) pri = 1u;
            return;
        }
        if (cycle_ % n != 0) return;  // 同一保持窗内激励不变
        uint32_t r1 = xorshift32(seed + (uint32_t)window * 0x9e3779b9u);
        uint32_t r2 = xorshift32(r1 ^ 0xabcdef01u);
        if (worst || window % 3 == 0) {
            req = (1u << (window % n)) & mask;  // 单个旋转请求：最坏收敛趟数
        } else {
            req = r1 & mask;
            if (req == 0u) req = 1u;  // 每窗至少一个请求，保证不动点唯一
        }
        pri = r2 & mask;
    }
};

// FNV-1a 32 位指纹，逐拍累积输出 g。
inline uint32_t fnv_step(uint32_t h, uint32_t v) {
    h ^= v;
    h *= 0x01000193u;
    return h;
}

inline long read_rss_kb() {
    FILE* f = fopen("/proc/self/status", "r");
    if (!f) return -1;
    char line[256];
    long rss = -1;
    while (fgets(line, sizeof(line), f)) {
        if (sscanf(line, "VmHWM: %ld kB", &rss) == 1) break;
    }
    fclose(f);
    return rss;
}
#endif
