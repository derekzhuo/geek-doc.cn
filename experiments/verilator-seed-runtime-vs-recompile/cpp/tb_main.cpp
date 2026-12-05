#include "Vtb_top.h"
#include "Vtb_top___024root.h"
#include "Vtb_top_tb_top.h"
#include "verilated.h"

int main(int argc, char** argv) {
    Verilated::commandArgs(argc, argv);
    Vtb_top* tb = new Vtb_top;
    tb->rootp->tb_top->clk = 0;
    tb->eval();
    while (!tb->rootp->tb_top->done) {
        tb->rootp->tb_top->clk = !tb->rootp->tb_top->clk;
        tb->eval();
    }
    tb->final();
    delete tb;
    return 0;
}
