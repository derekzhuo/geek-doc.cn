// Clock driver for the signedness matrix testbench.
// One half-cycle per eval, matching the project's --no-timing Verilator flow.
#include "Vtb_signed.h"
#include "verilated.h"
#include <cstdio>

int main(int argc, char** argv) {
    Verilated::commandArgs(argc, argv);
    Vtb_signed* tb = new Vtb_signed;

    int time_ps = 0;
    tb->clk = 0;
    tb->eval();

    while (!Verilated::gotFinish() && time_ps < 5000) {
        tb->clk = 0;
        tb->eval();
        time_ps += 5;
        tb->clk = 1;
        tb->eval();
        time_ps += 5;
    }

    int status = tb->tb_status;
    delete tb;
    if (time_ps >= 5000) {
        std::printf("TIMEOUT: testbench did not finish\n");
        return 2;
    }
    return status;
}
