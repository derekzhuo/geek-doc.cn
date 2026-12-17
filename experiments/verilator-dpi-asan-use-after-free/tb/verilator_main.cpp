#include "Vtop.h"
#include "verilated.h"
#include "dpi_control.h"

#include <cstdio>

int main(int argc, char **argv) {
    Verilated::commandArgs(argc, argv);

    Vtop top;
    top.eval();
    top.final();

    const int dpi_status = dpi_finish();
    if (dpi_status != 0) {
        std::printf("TB_VECTOR_FAIL dpi_status=%d\n", dpi_status);
        return 2;
    }

    std::printf("TB_VECTOR_RETURNED\n");
    return 0;
}
