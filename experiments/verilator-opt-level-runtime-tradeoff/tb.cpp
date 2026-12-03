#include "Vmac_chain.h"
#include "verilated.h"
#include <cstdio>
#include <cstdint>
#include <chrono>

static vluint64_t main_time = 0;
static Vmac_chain* dut = nullptr;
static vluint64_t lfsr = 0x123456789abcdefULL;

static uint64_t next_lfsr() {
    // 63 位 Galois LFSR，确定性激励
    uint64_t bit = lfsr & 1ULL;
    lfsr >>= 1;
    if (bit) lfsr ^= 0xB800000000000000ULL;
    return lfsr;
}

int main(int argc, char** argv) {
    Verilated::commandArgs(argc, argv);
    long cycles = 2000000;
    if (argc > 1) cycles = atol(argv[1]);
    dut = new Vmac_chain;
    dut->rst_n = 0;
    dut->clk = 0;
    for (int i = 0; i < 4; i++) {
        dut->clk = !dut->clk; dut->eval();
        dut->clk = !dut->clk; dut->eval();
    }
    dut->rst_n = 1;

    uint64_t checksum = 0;
    auto t0 = std::chrono::steady_clock::now();
    for (long c = 0; c < cycles; c++) {
        dut->din = static_cast<vluint16_t>(next_lfsr() & 0xFFFF);
        dut->clk = 1; dut->eval();
        dut->clk = 0; dut->eval();
        checksum = checksum * 1315423911ULL ^ dut->dout;
        main_time += 2;
    }
    auto t1 = std::chrono::steady_clock::now();
    double secs = std::chrono::duration<double>(t1 - t0).count();
    printf("cycles=%ld checksum=0x%016llx runtime_s=%.4f kcycles_s=%.1f\n",
           cycles, (unsigned long long)checksum, secs, cycles / secs / 1000.0);
    delete dut;
    return 0;
}
