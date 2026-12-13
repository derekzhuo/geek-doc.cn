// 快照组后半程：新进程里从快照恢复，先打印恢复瞬间的模型状态，再跑到 N。
// DPI 外部状态的恢复策略由环境变量 DPI_RECOVERY 决定（naive/reopen/replay）。
#include "harness.hpp"
#include "verilated_save.h"

int main(int argc, char** argv) {
    Verilated::commandArgs(argc, argv);
    const char* snap = argc > 1 ? argv[1] : "results/snapshot.vmss";
    unsigned long M = argc > 2 ? std::stoul(argv[2]) : 1500000;
    unsigned long N = argc > 3 ? std::stoul(argv[3]) : 2000000;

    VerilatedContext* ctx = new VerilatedContext;
    Vacc_model* dut = new Vacc_model(ctx);

    auto t0 = std::chrono::steady_clock::now();
    VerilatedRestore reader;
    reader.open(snap);
    reader >> *dut;
    reader.close();
    auto t1 = std::chrono::steady_clock::now();
    double restore_ms = std::chrono::duration<double, std::milli>(t1 - t0).count();

    // 恢复瞬间：内部状态应与快照点逐位一致，此时 DPI 层尚未被触碰
    print_state("restored_instant", dut);

    Stim stim;
    stim.advance_to(M);  // 激励发生器跳到 M，跳变不计量
    double tail_ms = run_cycles(dut, stim, M, N - M);
    print_state("restore_final", dut);
    std::printf("RESULT group=restore M=%lu N=%lu restore_ms=%.3f tail_ms=%.3f "
                "total_ms=%.3f rss_kb=%ld recovery=%s\n",
                M, N, restore_ms, tail_ms, restore_ms + tail_ms, rss_hwm_kb(),
                getenv("DPI_RECOVERY") ? getenv("DPI_RECOVERY") : "naive");
    dpi_close();
    delete dut; delete ctx;
    return 0;
}
