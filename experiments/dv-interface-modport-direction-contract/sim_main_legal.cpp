#include "Vtop_legal.h"
#include "verilated.h"

#include <cstdio>

int main(int argc, char** argv) {
    Verilated::commandArgs(argc, argv);
    Vtop_legal top;
    top.eval();
    const bool pass = top.req == 1 && top.ready == 1;
    std::printf("%s req=%u ready=%u\n",
                pass ? "LEGAL_FUNCTION_PASS" : "LEGAL_FUNCTION_FAIL",
                top.req, top.ready);
    top.final();
    return pass ? 0 : 1;
}
