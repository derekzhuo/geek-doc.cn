#ifndef SIM_KERNEL_HPP
#define SIM_KERNEL_HPP

#include <cstdint>
#include <vector>

// 确定性的多 TU 仿真负载：模板运算核 + 分层调用，便于观察 -O2 内联后的
// 调试信息质量与崩溃栈符号化。所有路径都不依赖随机数，重复运行签名一致。

template <typename T>
struct MixCore {
    // 标记 inline 并在 -O2 下会被跨 TU 内联，是检验调试信息能否还原
    // 源文件/行号的关键热点。
    inline T step(T state, T sample) const {
        T v = state ^ (sample + 0x9e3779b9u);
        v = (v << 7) | (v >> (sizeof(T) * 8 - 7));
        v += sample * 0x85ebca6bu;
        return v;
    }
};

struct Datapath {
    std::vector<uint32_t> fifo;
    uint32_t signature = 0;

    void push(uint32_t sample);
    uint32_t drain_cycles(uint32_t cycles);
};

// 模型层：再包一层调用，制造 main -> model -> core 的多层栈。
struct TrafficModel {
    Datapath path;
    uint32_t run(uint32_t cycles);
    // 故意的故障路径：传入空指针触发段错误，用于 gdb/strip 对照。
    uint32_t faulting_run(const uint32_t* config, uint32_t cycles);
};

#endif
