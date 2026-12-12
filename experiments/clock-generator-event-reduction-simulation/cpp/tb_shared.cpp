// 结构 B harness：单一共享时钟，每个半周期只翻转一次、eval 一轮，
// 分频使能在 RTL 内部只生成一份并扇出给全部消费模块。
// 用法：tb_shared <half_cycles> <out_prefix>
#include <cstdlib>
#include <iostream>
#include <string>
#include <vector>
#include "Vtop_shared.h"
#include "verilated.h"
#include "stim.hpp"

#ifndef N_CONSUMERS
#define N_CONSUMERS 8
#endif

static const int EDGE_CAP = 64;

int main(int argc, char **argv) {
    Verilated::commandArgs(argc, argv);
    if (argc < 3) {
        std::cerr << "usage: tb_shared <half_cycles> <out_prefix>\n";
        return 2;
    }
    const uint64_t half_cycles = std::strtoull(argv[1], nullptr, 10);
    const std::string prefix = argv[2];

    auto *top = new Vtop_shared;
    std::vector<int> prev_count(N_CONSUMERS, 0);

    std::ofstream edge(prefix + ".edge.tsv");
    edge << "tick\tconsumer\tdata\tchecksum\tsample_count\n";
    int edge_lines = 0;

    uint64_t eval_count = 0;
    uint64_t clk_toggles = 0;
    clkred::WallTimer timer;

    top->rst_n = 0;
    top->clk = 0;
    top->eval();
    ++eval_count;

    for (uint64_t t = 0; t < half_cycles; ++t) {
        top->rst_n = (t >= 4) ? 1 : 0;
        for (int i = 0; i < N_CONSUMERS; ++i)
            top->stim[i] = clkred::stim_value(i, t);

        top->clk ^= 1u;
        ++clk_toggles;
        top->eval();
        ++eval_count;

        if (edge_lines < EDGE_CAP) {
            for (int i = 0; i < N_CONSUMERS; ++i) {
                int cur = top->sample_count[i];
                if (cur > prev_count[i]) {
                    char buf[32];
                    snprintf(buf, sizeof(buf), "%08x", top->checksum[i]);
                    edge << t << '\t' << i << '\t'
                         << static_cast<uint16_t>(top->stim[i])
                         << '\t' << buf << '\t' << cur << '\n';
                    ++edge_lines;
                    if (edge_lines >= EDGE_CAP) break;
                }
                prev_count[i] = cur;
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
    std::cout << "METRICS mode=shared_normal"
              << " half_cycles=" << half_cycles
              << " eval_count=" << eval_count
              << " clk_toggles=" << clk_toggles
              << " wall_ms=" << timer.elapsed_ms()
              << " max_rss_kb=" << rss_kb << '\n';

    top->final();
    delete top;
    return 0;
}
