#include "Vfault_dut.h"
#include "verilated.h"
#include <cstdio>

int main(int argc, char** argv) {
    Verilated::commandArgs(argc, argv);
    Vfault_dut dut;
    const int inputs[4][2] = {{0, 0}, {0, 1}, {1, 0}, {1, 1}};
    for (const auto& input : inputs) {
        dut.a = input[0];
        dut.b = input[1];
        dut.eval();
        std::printf("TWOSTATE_OBS a=%d b=%d y=%d\n", input[0], input[1], static_cast<int>(dut.y));
    }
    dut.final();
    return 0;
}
