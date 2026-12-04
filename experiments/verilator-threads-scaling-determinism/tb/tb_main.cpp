#include <cstdint>
#include <cstdio>
#include <cstdlib>
#include <cstring>

#include "Vmulti_pipe.h"
#include "verilated.h"

static vluint64_t main_time = 0;

int main(int argc, char** argv) {
    int cycles = 1000000;
    for (int i = 1; i < argc; ++i) {
        if (std::strcmp(argv[i], "--cycles") == 0 && i + 1 < argc)
            cycles = std::atoi(argv[++i]);
    }

    Verilated::commandArgs(argc, argv);
    Vmulti_pipe* dut = new Vmulti_pipe;

    dut->clk = 0;
    dut->rst_n = 0;
    dut->enable = 0;
    dut->eval();
    for (int i = 0; i < 4; ++i) {
        dut->clk = !dut->clk;
        dut->eval();
        ++main_time;
    }
    dut->rst_n = 1;
    dut->enable = 1;

    for (int i = 0; i < cycles; ++i) {
        dut->clk = 0;
        dut->eval();
        ++main_time;
        dut->clk = 1;
        dut->eval();
        ++main_time;
    }

    uint64_t folded = 0;
    for (int i = 0; i < 16; ++i) {
        std::printf("channel[%02d] valid=%u data=0x%04x checksum=0x%08lx\n",
                    i, dut->valid[i], dut->data[i],
                    static_cast<unsigned long>(dut->checksum[i]));
        folded ^= static_cast<uint64_t>(dut->checksum[i]) * 0x9E3779B97F4A7C15ULL;
        folded = (folded << 7) | (folded >> 57);
    }
    std::printf("cycles=%d signature=0x%016lx\n", cycles,
                static_cast<unsigned long>(folded));

    delete dut;
    return 0;
}
