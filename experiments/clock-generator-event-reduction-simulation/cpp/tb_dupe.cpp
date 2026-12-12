// 结构 A harness：N 条独立时钟线，每条时钟翻转后单独 eval 一轮，
// 对应事件驱动仿真器里 N 个独立时钟事件入队。
// 用法：tb_dupe <half_cycles> <out_prefix> <normal|phase>
#include <cstdlib>
#include <cstring>
#include <iostream>
#include <string>
#include <vector>
#include "Vtop_dupe.h"
#include "verilated.h"
#include "stim.hpp"

#ifndef N_CONSUMERS
#define N_CONSUMERS 8
#endif

static const int EDGE_CAP = 64;

int main(int argc, char **argv) {
    Verilated::commandArgs(argc, argv);
    if (argc < 4) {
        std::cerr << "usage: tb_dupe <half_cycles> <out_prefix> <normal|phase>\n";
        return 2;
    }
    const uint64_t half_cycles = std::strtoull(argv[1], nullptr, 10);
    const std::string prefix = argv[2];
    const bool phase_fault = std::strcmp(argv[3], "phase") == 0;
    const int shift_idx = 0;

    auto *top = new Vtop_dupe;
    std::vector<uint8_t> clk_level(N_CONSUMERS, 0);
    std::vector<int> prev_count(N_CONSUMERS, 0);
    std::vector<uint32_t> prev_cs(N_CONSUMERS, 0);

    std::ofstream edge(prefix + ".edge.tsv");
    edge << "tick\tconsumer\tdata\tchecksum\tsample_count\n";
    int edge_lines = 0;

    uint64_t eval_count = 0;
    uint64_t clk_toggles = 0;
    clkred::WallTimer timer;

    top->rst_n = 0;
    for (int i = 0; i < N_CONSUMERS; ++i) top->clks[i] = 0;
    top->eval();
    ++eval_count;

    for (uint64_t t = 0; t < half_cycles; ++t) {
        top->rst_n = (t >= 4) ? 1 : 0;
        for (int i = 0; i < N_CONSUMERS; ++i)
            top->stim[i] = clkred::stim_value(i, t);

        for (int i = 0; i < N_CONSUMERS; ++i) {
            // 阴性对照：0 号时钟晚一个半周期开始，相位永久错开半拍
            if (phase_fault && i == shift_idx && t == 0) continue;
            clk_level[i] ^= 1u;
            top->clks[i] = clk_level[i];
            ++clk_toggles;
            top->eval();
            ++eval_count;

            if (edge_lines < EDGE_CAP) {
                int cur = top->sample_count[i];
                if (cur > prev_count[i]) {
                    char buf[32];
                    snprintf(buf, sizeof(buf), "%08x", top->checksum[i]);
                    edge << t << '\t' << i << '\t'
                         << static_cast<uint16_t>(top->stim[i])
                         << '\t' << buf << '\t' << cur << '\n';
                    ++edge_lines;
                }
                prev_count[i] = cur;
                prev_cs[i] = top->checksum[i];
            }
        }
    }

    std::vector<uint32_t> cs(N_CONSUMERS);
    std::vector<int> cnt(N_CONSUMERS);
    for (int i = 0; i < N_CONSUMERS; ++i) {
        cs[i] = top->checksum[i];
        cnt[i] = top->sample_count[i];
    }
    clkred::write_checksum(prefix + ".checksum.tsv", N_CONSUMERS, cs, cnt);
    edge.close();

    const long rss_kb = clkred::read_vmhwm_kb();
    std::cout << "METRICS mode=dupe_" << (phase_fault ? "phase" : "normal")
              << " half_cycles=" << half_cycles
              << " eval_count=" << eval_count
              << " clk_toggles=" << clk_toggles
              << " wall_ms=" << timer.elapsed_ms()
              << " max_rss_kb=" << rss_kb << '\n';

    top->final();
    delete top;
    return 0;
}
