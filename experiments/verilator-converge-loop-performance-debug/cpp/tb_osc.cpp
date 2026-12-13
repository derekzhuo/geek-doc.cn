#include <cstdio>
#include "Vosc.h"
#include "verilated.h"

// 振荡环探针：seed 阶段先收敛到固定电平，en 拉高后环失去不动点，
// 预期被 Verilator 运行时收敛上限中止（SIGABRT，退出码 134）。
int main(int argc, char** argv) {
    Verilated::commandArgs(argc, argv);
    auto* dut = new Vosc;
    dut->en = 0;
    dut->seed = 1;
    dut->eval();
    printf("seed settled: x=%d\n", (int)dut->x);
    dut->en = 1;
    printf("enabling oscillator ring (no fixed point)\n");
    dut->eval();
    printf("UNEXPECTED: eval returned without convergence error\n");
    dut->final();
    delete dut;
    return 0;
}
