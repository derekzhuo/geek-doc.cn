// Minimal clock driver for the stale-header lab.
#include "Vdut.h"
#include "verilated.h"

#include <cstdio>

vluint64_t main_time = 0;
double sc_time_stamp() { return main_time; }

int main(int argc, char** argv) {
    Verilated::commandArgs(argc, argv);
    Vdut* dut = new Vdut;

    dut->rst_n = 0;
    dut->a = 0;
    dut->b = 0;
    dut->clk = 0;
    dut->eval();

    for (int cycle = 1; cycle <= 4; ++cycle) {
        dut->clk = 0;
        dut->eval();
        main_time += 5;
        dut->rst_n = 1;
        dut->a = cycle * 10;
        dut->b = cycle;
        dut->clk = 1;
        dut->eval();
        main_time += 5;
        std::printf("cycle %d result=%u\n", cycle, dut->result);
    }

    delete dut;
    std::printf("PASS stale header lab smoke\n");
    return 0;
}
