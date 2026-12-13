// 冷启动组：从上电复位一路跑到 N 周期，分段计量初始化段（前 M 周期）与全程。
#include "harness.hpp"

int main(int argc, char** argv) {
    Verilated::commandArgs(argc, argv);
    unsigned long N = argc > 1 ? std::stoul(argv[1]) : 2000000;
    unsigned long M = argc > 2 ? std::stoul(argv[2]) : 1500000;

    VerilatedContext* ctx = new VerilatedContext;
    Vacc_model* dut = new Vacc_model(ctx);
    Stim stim;
    dpi_open();
    reset_dut(dut);

    auto t0 = std::chrono::steady_clock::now();
    double init_ms = run_cycles(dut, stim, 0, M);
    double tail_ms = run_cycles(dut, stim, M, N - M);
    auto t1 = std::chrono::steady_clock::now();
    double total_ms = std::chrono::duration<double, std::milli>(t1 - t0).count();

    print_state("cold_final", dut);
    std::printf("RESULT group=cold N=%lu M=%lu init_ms=%.3f tail_ms=%.3f "
                "total_ms=%.3f rss_kb=%ld\n",
                N, M, init_ms, tail_ms, total_ms, rss_hwm_kb());
    dpi_close();
    delete dut; delete ctx;
    return 0;
}
