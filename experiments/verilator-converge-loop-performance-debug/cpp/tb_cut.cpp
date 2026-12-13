#include <cstdio>
#include <cstdlib>
#include <vector>
#include <chrono>
#include "Vring_cut.h"
#include "verilated.h"
#include "stim.hpp"

#ifndef N_OVERRIDE
#define N_OVERRIDE 16
#endif

// 打拍拆环模型：低电平相位采样组合输出（此时 g_q 仍是上一拍值），
// 上升沿更新 g_q；C++ 金模型按同一递推逐拍自检。
// 激励每 N 拍保持，窗口末 g 已传播完整环，与 loop/flat 不动点对账。
int main(int argc, char** argv) {
    Verilated::commandArgs(argc, argv);
    int cycles = argc > 1 ? atoi(argv[1]) : 200000;
    const char* prefix = argc > 2 ? argv[2] : "results/func_cut";
    int mode = 0;
    if (argc > 3) {
        std::string m = argv[3];
        mode = (m == "worst") ? 1 : (m == "worstcycle") ? 2 : 0;
    }
    const int n = N_OVERRIDE;

    auto* dut = new Vring_cut;
    Stim stim(0x1234abcd, n, mode);
    std::vector<uint32_t> g_q(n, 0);
    uint32_t checksum = 0x811c9dc5u;
    long eval_count = 0;
    long self_check_fail = 0;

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
        dut->clk = 0;
        dut->eval();  // 低电平：g 由新输入与旧 g_q 组合得到
        eval_count++;

        // C++ 金模型：g[i] = req[i] ? pri[i] : g_q[PREV]
        std::vector<uint32_t> g(n, 0);
        uint32_t mask = (n >= 32) ? 0xffffffffu : ((1u << n) - 1u);
        for (int i = 0; i < n; i++) {
            int prev = (i == 0) ? n - 1 : i - 1;
            g[i] = ((stim.req >> i) & 1u) ? ((stim.pri >> i) & 1u)
                                          : (g_q[prev] & 1u);
        }
        uint32_t golden = 0;
        for (int i = 0; i < n; i++) golden |= (g[i] & 1u) << i;
        if ((uint32_t)dut->g != (golden & mask)) self_check_fail++;

        uint32_t gout = (uint32_t)dut->g & mask;
        checksum = fnv_step(checksum, gout);
        if (t < 64) fprintf(fe, "%d\t%08x\n", t, gout);
        if (t % n == n - 1) fprintf(fw, "%d\t%08x\n", t / n, gout);

        dut->clk = 1;
        dut->eval();  // 上升沿：g_q <= g
        eval_count++;
        for (int i = 0; i < n; i++) g_q[i] = g[i] & 1u;
    }
    auto t1 = std::chrono::steady_clock::now();
    double wall_ms = std::chrono::duration<double, std::milli>(t1 - t0).count();

    fclose(fe);
    fclose(fw);
    FILE* fs = fopen(path_sum, "w");
    fprintf(fs, "mode\tchecksum\tsamples\ncut\t%08x\t%d\n", checksum, cycles);
    fclose(fs);

    long rss = read_rss_kb();
    printf("METRICS mode=cut cycles=%d eval_count=%ld wall_ms=%.3f "
           "ns_per_cycle=%.3f max_rss_kb=%ld checksum=%08x self_check_fail=%ld\n",
           cycles, eval_count, wall_ms, wall_ms * 1e6 / cycles, rss,
           checksum, self_check_fail);
    if (self_check_fail != 0) {
        printf("SELF_CHECK FAIL %ld mismatches against C++ golden model\n",
               self_check_fail);
        return 2;
    }
    printf("SELF_CHECK PASS every cycle matches registered golden model\n");

    dut->final();
    delete dut;
    return 0;
}
