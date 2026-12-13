// 快照组前半程：跑到 M 周期，把 Verilator 模型状态序列化到快照文件。
#include <sys/stat.h>
#include "harness.hpp"
#include "verilated_save.h"

int main(int argc, char** argv) {
    Verilated::commandArgs(argc, argv);
    unsigned long M = argc > 1 ? std::stoul(argv[1]) : 1500000;
    const char* snap = argc > 2 ? argv[2] : "results/snapshot.vmss";

    VerilatedContext* ctx = new VerilatedContext;
    Vacc_model* dut = new Vacc_model(ctx);
    Stim stim;
    dpi_open();
    reset_dut(dut);
    double run_ms = run_cycles(dut, stim, 0, M);
    print_state("at_save", dut);
    dpi_close();  // 落盘外部文件，模拟真实流程里快照点的 flush 动作

    auto t0 = std::chrono::steady_clock::now();
    VerilatedSave saver;
    saver.open(snap);
    saver << *dut;
    saver.close();
    auto t1 = std::chrono::steady_clock::now();
    double save_ms = std::chrono::duration<double, std::milli>(t1 - t0).count();

    struct stat st;
    stat(snap, &st);
    std::printf("RESULT group=save M=%lu run_ms=%.3f save_ms=%.3f "
                "snapshot_bytes=%lld rss_kb=%ld\n",
                M, run_ms, save_ms, (long long)st.st_size, rss_hwm_kb());
    delete dut; delete ctx;
    return 0;
}
