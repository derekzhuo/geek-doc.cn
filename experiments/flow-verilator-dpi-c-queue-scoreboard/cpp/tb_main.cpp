// 仿真主程序：翻时钟、逐拍 eval，结束后读 SV 侧 tb_status 作为退出码。
// 周期上限即看门狗，防止 testbench 死循环。
#include "Vtb_top.h"

#include "verilated.h"

int main(int argc, char** argv) {
    Verilated::commandArgs(argc, argv);
    Vtb_top* top = new Vtb_top;

    long long cycles = 0;
    const long long MAX_CYCLES = 200000;

    top->clk = 0;
    top->eval();
    while (!Verilated::gotFinish() && cycles < MAX_CYCLES) {
        top->clk = 0;
        top->eval();
        top->clk = 1;
        top->eval();
        ++cycles;
    }

    int rc = 0;
    if (cycles >= MAX_CYCLES && !Verilated::gotFinish()) {
        VL_PRINTF("[MAIN] watchdog timeout after %lld cycles\n", cycles);
        rc = 2;
    } else {
        rc = top->tb_status;  // 0=PASS 1=FAIL
    }

    delete top;
    return rc;
}
