#include <cstdio>
#include <cstdlib>
#include <string>
#include "Vtop.h"
#include "verilated.h"

int main(int argc, char** argv) {
    Verilated::commandArgs(argc, argv);
    Vtop* top = new Vtop("TOP");

    int cycles = 2000;
    for (int i = 1; i < argc; ++i) {
        if (std::string(argv[i]) == "--cycles" && i + 1 < argc) {
            cycles = std::atoi(argv[++i]);
        }
    }

    top->clk = 0;
    top->rst_n = 0;
    top->op = 0;
    for (int i = 0; i < 4; ++i) {
        top->clk = !top->clk;
        top->eval_step();
    }
    top->rst_n = 1;

    for (int i = 0; i < cycles; ++i) {
        top->op = static_cast<unsigned char>(i & 0xF);
        top->clk = 0;
        top->eval_step();
        top->clk = 1;
        top->eval_step();
    }

    std::printf("cycles=%d checksum=0x%016llx last_out=0x%08x\n",
                cycles,
                static_cast<unsigned long long>(top->checksum),
                static_cast<unsigned>(top->last_out));

    delete top;
    return 0;
}
