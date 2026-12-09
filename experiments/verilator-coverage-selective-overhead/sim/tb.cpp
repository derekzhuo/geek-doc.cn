// 同一份 harness 同时服务三种构建：基线（无插桩）、仅行覆盖、行+翻转覆盖。
// 是否存在覆盖率写盘调用由 Verilator 定义的 VM_COVERAGE 宏决定，三种构建的激励、
// 周期数与 checksum 折叠逻辑完全一致。
#include "Vdut.h"
#include "verilated.h"
#include <cstdint>
#include <cstdio>
#include <cstdlib>
#include <cstring>

// Verilator 始终定义 VM_COVERAGE（关闭时为 0），必须用 #if 而不是 #ifdef
#if VM_COVERAGE
#include "verilated_cov.h"
#endif

namespace {
constexpr uint64_t LFSR_MASK = (1ULL << 63) - 1;

struct GaloisLfsr {
    uint64_t state;
    explicit GaloisLfsr(uint64_t seed) : state(seed ? seed : 1) {}
    uint64_t next() {
        uint64_t bit = (state >> 62) ^ (state >> 63);
        state = ((state << 1) | (bit & 1ULL)) & LFSR_MASK;
        return state;
    }
};

void clock_cycle(Vdut* dut) {
    dut->clk = 0;
    dut->eval();
    dut->clk = 1;
    dut->eval();
}
}  // namespace

int main(int argc, char** argv) {
    Verilated::commandArgs(argc, argv);

    int seed = (argc > 1) ? std::atoi(argv[1]) : 1;
    long cycles = (argc > 2) ? std::atol(argv[2]) : 2000000L;
    const char* cov_file = (argc > 3) ? argv[3] : nullptr;

    Vdut* dut = new Vdut;
    dut->rst_n = 0;
    dut->clk = 0;
    dut->op = 0;
    dut->a = 0;
    dut->b = 0;
    for (int i = 0; i < 4; ++i) clock_cycle(dut);
    dut->rst_n = 1;
    clock_cycle(dut);

    // 种子参与初值，但对同一种子三种构建拿到的序列逐拍相同
    GaloisLfsr rng((static_cast<uint64_t>(seed) << 32) ^ 0x9e3779b97f4a7c15ULL);
    uint64_t signature = 0xcbf29ce484222325ULL;

    for (long c = 0; c < cycles; ++c) {
        uint64_t x = rng.next();
        uint64_t y = rng.next();
        uint64_t z = rng.next();
        dut->op = static_cast<uint8_t>(x & 0x7U);
        dut->a = static_cast<uint32_t>(y & 0xffffffffULL);
        dut->b = static_cast<uint32_t>(z & 0xffffffffULL);
        clock_cycle(dut);
        for (int lane = 0; lane < 8; ++lane) {
            uint64_t v = dut->result[lane];
            signature ^= v + 0x9e3779b97f4a7c15ULL + (signature << 6) + (signature >> 2);
        }
    }

    std::printf("SEED=%d CYCLES=%ld SIGNATURE=0x%016lx\n", seed, cycles, signature);

#if VM_COVERAGE
    if (cov_file != nullptr) {
        VerilatedCov::write(cov_file);
        std::printf("COVERAGE_FILE=%s\n", cov_file);
    }
#endif

    delete dut;
    return 0;
}
