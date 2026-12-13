// 三个 testbench 共用的确定性激励、复位流程与计量工具。
#ifndef HARNESS_HPP
#define HARNESS_HPP
#include <cstdio>
#include <cstdint>
#include <chrono>
#include <string>
#include "Vacc_model.h"
#include "verilated.h"

extern "C" void dpi_open();
extern "C" long dpi_get_offset();
extern "C" unsigned int dpi_side_checksum();
extern "C" long dpi_record_count();
extern "C" void dpi_close();

struct Stim {
    uint32_t xs = 0x9e3779b9u;
    uint32_t next32() {
        xs ^= xs << 13; xs ^= xs >> 17; xs ^= xs << 5;
        return xs;
    }
    // 跳到绝对周期 t 的激励状态（恢复进程用，跳变不计入测量段）
    void advance_to(unsigned long t) {
        for (unsigned long i = 0; i < t; ++i) next32();
    }
    void drive(Vacc_model* dut, unsigned long t) {
        uint32_t r = next32();
        dut->vld = (t % 64 == 5) ? 1 : 0;
        dut->data = r & 0xffu;
    }
};

inline void reset_dut(Vacc_model* dut) {
    dut->rst_n = 0;
    for (int i = 0; i < 4; ++i) {
        dut->clk = 0; dut->eval();
        dut->clk = 1; dut->eval();
    }
    dut->rst_n = 1;
}

// 从绝对周期 start 跑 count 个周期，返回墙钟毫秒
inline double run_cycles(Vacc_model* dut, Stim& stim,
                         unsigned long start, unsigned long count) {
    auto t0 = std::chrono::steady_clock::now();
    for (unsigned long t = start; t < start + count; ++t) {
        dut->clk = 0; dut->eval();
        stim.drive(dut, t);
        dut->clk = 1; dut->eval();
    }
    auto t1 = std::chrono::steady_clock::now();
    return std::chrono::duration<double, std::milli>(t1 - t0).count();
}

inline long rss_hwm_kb() {
    FILE* f = std::fopen("/proc/self/status", "r");
    if (!f) return -1;
    char line[256]; long kb = -1;
    while (std::fgets(line, sizeof(line), f)) {
        if (std::sscanf(line, "VmHWM: %ld kB", &kb) == 1) break;
    }
    std::fclose(f);
    return kb;
}

inline void print_state(const char* tag, Vacc_model* dut) {
    std::printf("STATE %s cycle=%u lfsr=%08x checksum=%08x "
                "dpi_offset=%ld dpi_records=%ld dpi_side=%08x\n",
                tag, dut->cycle_count, dut->lfsr, dut->checksum,
                dpi_get_offset(), dpi_record_count(), dpi_side_checksum());
}
#endif
