#include "sim_kernel.hpp"

uint32_t TrafficModel::run(uint32_t cycles) {
    for (uint32_t i = 0; i < cycles; ++i) {
        path.push(i * 2654435761u + 1u);
    }
    return path.drain_cycles(cycles);
}

uint32_t TrafficModel::faulting_run(const uint32_t* config, uint32_t cycles) {
    // 调用方在故障实验里传入 nullptr，解引用发生在内联 helper 之下，
    // 用来区分带调试信息、分离符号与全 strip 三种二进制的栈可读性。
    uint32_t gate = *config;
    for (uint32_t i = 0; i < cycles; ++i) {
        path.push(i + gate);
    }
    return path.drain_cycles(cycles);
}
