// Clock driver for the x-initial comparison testbench.
#include "Vtb_xinit.h"
#include "verilated.h"
#include <cstdio>

int main(int argc, char** argv) {
    Verilated::commandArgs(argc, argv);
    Vtb_xinit* tb = new Vtb_xinit;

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
