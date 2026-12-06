#include "Vwarn_demo.h"
#include "verilated.h"

static vluint64_t main_time = 0;

int main(int argc, char** argv) {
    Verilated::commandArgs(argc, argv);
    Vwarn_demo* dut = new Vwarn_demo;

    dut->rst_n = 0;
    dut->strobe_in = 1;
    dut->eval();

    dut->rst_n = 1;
    for (int i = 0; i < 4; ++i) {
        dut->clk = main_time & 1;
        dut->wide_data = 0xF0F0 + static_cast<uint16_t>(main_time);
        dut->eval();
        ++main_time;
    }
    dut->clk = 0;
    dut->eval();

    delete dut;
    return 0;
}
