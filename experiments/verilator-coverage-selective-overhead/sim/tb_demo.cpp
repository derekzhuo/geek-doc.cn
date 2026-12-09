// cov_off_demo 的最小 harness：跑固定节拍后把覆盖率写到默认 coverage.dat
#include "Vcov_off_demo.h"
#include "verilated.h"
#include "verilated_cov.h"
#include <cstdint>

int main(int argc, char** argv) {
    Verilated::commandArgs(argc, argv);
    Vcov_off_demo* dut = new Vcov_off_demo;
    dut->rst_n = 0;
    dut->clk = 0;
    dut->en = 0;
    dut->d = 0;
    for (int i = 0; i < 4; ++i) {
        dut->clk = 0; dut->eval();
        dut->clk = 1; dut->eval();
    }
    dut->rst_n = 1;
    for (int c = 0; c < 32; ++c) {
        dut->en = (c & 1);
        dut->d = static_cast<uint8_t>(c * 7);
        dut->clk = 0; dut->eval();
        dut->clk = 1; dut->eval();
    }
    VerilatedCov::write("coverage.dat");
    delete dut;
    return 0;
}
