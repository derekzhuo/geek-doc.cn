// 两个 harness 共用的确定性激励、度量与文件辅助。
#ifndef CLKRED_STIM_HPP
#define CLKRED_STIM_HPP

#include <cstdint>
#include <cstdio>
#include <fstream>
#include <string>
#include <vector>
#include <chrono>
#include <fcntl.h>
#include <unistd.h>

namespace clkred {

// 16 位 LFSR，同一 tick 在两种结构下产生完全相同的激励。
inline uint16_t lfsr16(uint64_t tick) {
    static uint16_t state = 0xACE1;
    (void)tick;
    uint16_t bit = ((state >> 0) ^ (state >> 2) ^
                    (state >> 3) ^ (state >> 5)) & 1u;
    state = (state >> 1) | static_cast<uint16_t>(bit << 15);
    return state;
}

inline uint16_t stim_value(int idx, uint64_t tick) {
    return static_cast<uint16_t>(lfsr16(tick) ^
                                 static_cast<uint16_t>(idx * 0x235f));
}

inline long read_vmhwm_kb() {
    std::ifstream f("/proc/self/status");
    std::string key;
    long kb = 0;
    while (f >> key) {
        if (key == "VmHWM:") {
            f >> kb;
            break;
        }
    }
    return kb;
}

struct WallTimer {
    std::chrono::steady_clock::time_point t0 =
        std::chrono::steady_clock::now();
    double elapsed_ms() const {
        return std::chrono::duration<double, std::milli>(
                   std::chrono::steady_clock::now() - t0)
            .count();
    }
};

inline void write_checksum(const std::string &path, int n,
                           const std::vector<uint32_t> &cs,
                           const std::vector<int> &cnt) {
    std::ofstream o(path);
    o << "consumer\tchecksum\tsample_count\n";
    for (int i = 0; i < n; ++i) {
        char buf[32];
        snprintf(buf, sizeof(buf), "%08x", cs[i]);
        o << i << '\t' << buf << '\t' << cnt[i] << '\n';
    }
}

}  // namespace clkred

#endif
