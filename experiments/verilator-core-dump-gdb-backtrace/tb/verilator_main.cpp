#include "Vtop.h"
#include "verilated.h"
#include "dpi_control.h"

#include <cstdio>

int main(int argc, char **argv) {
    Verilated::commandArgs(argc, argv);
    dpi_set_crash(Verilated::commandArgsPlusMatch("crash")[0] != '\0');

    Vtop top;
    top.eval();
    top.final();

    std::printf("TB_NORMAL_DONE\n");
    return 0;
}
