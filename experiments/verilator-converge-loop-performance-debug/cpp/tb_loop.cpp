#include <cstdio>
#include <cstdlib>
#include <chrono>
#include "Vring_loop.h"
#include "verilated.h"
#include "stim.hpp"

#ifndef N_OVERRIDE
#define N_OVERRIDE 16
#endif

// 用法：tb_loop <cycles> <outprefix> [perturb]
// perturb 在固定窗口翻转 pri[0]，用于验证指纹对账真能发现差异。
int main(int argc, char** argv) {
    Verilated::commandArgs(argc, argv);
    int cycles = argc > 1 ? atoi(argv[1]) : 200000;
    const char* prefix = argc > 2 ? argv[2] : "results/func_loop";
    bool perturb = argc > 3 && std::string(argv[3]) == "perturb";
    int mode = 0;
    if (argc > 4) {
        std::string m = argv[4];
        mode = (m == "worst") ? 1 : (m == "worstcycle") ? 2 : 0;
    }
    const int n = N_OVERRIDE;

    auto* dut = new Vring_loop;
    Stim stim(0x1234abcd, n, mode);
    uint32_t checksum = 0x811c9dc5u;
    long eval_count = 0;

    char path_edge[512], path_win[512], path_sum[512];
    snprintf(path_edge, sizeof(path_edge), "%s.edge.tsv", prefix);
    snprintf(path_win, sizeof(path_win), "%s.window.tsv", prefix);
    snprintf(path_sum, sizeof(path_sum), "%s.checksum.tsv", prefix);
    FILE* fe = fopen(path_edge, "w");
    FILE* fw = fopen(path_win, "w");

    auto t0 = std::chrono::steady_clock::now();
    for (int t = 0; t < cycles; t++) {
        stim.advance(t);
        dut->req = stim.req;
        dut->pri = stim.pri;
        if (perturb && stim.cycle / n == 1) {
            // 确定性扰动：窗口 1 强制为单请求全 1 传播，必然改变不动点
            dut->req = 1u;
            dut->pri = 1u;
        }
        dut->eval();
        eval_count++;
        uint32_t g = (uint32_t)dut->g;
        checksum = fnv_step(checksum, g);
        if (t < 64) fprintf(fe, "%d\t%08x\n", t, g);
        if (t % n == n - 1)
            fprintf(fw, "%d\t%08x\n", t / n, g);
    }
    auto t1 = std::chrono::steady_clock::now();
    double wall_ms = std::chrono::duration<double, std::milli>(t1 - t0).count();

    fclose(fe);
    fclose(fw);
    FILE* fs = fopen(path_sum, "w");
    fprintf(fs, "mode\tchecksum\tsamples\nloop\t%08x\t%d\n", checksum, cycles);
    fclose(fs);

    long rss = read_rss_kb();
    printf("METRICS mode=loop cycles=%d eval_count=%ld wall_ms=%.3f "
           "ns_per_cycle=%.3f max_rss_kb=%ld checksum=%08x%s\n",
           cycles, eval_count, wall_ms, wall_ms * 1e6 / cycles, rss,
           checksum, perturb ? " note=perturb" : "");

    dut->final();
    delete dut;
    return 0;
}
