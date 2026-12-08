#include "Vtop.h"
#include "verilated.h"
#include <cstdio>

// A second, distinct path-leak channel on the C++ side: __FILE__ is expanded by
// the preprocessor into an absolute path when the compiler is invoked with one.
// Unlike Verilator's baked Verilog-source literal, this one responds to
// -ffile-prefix-map, which lets the experiment prove the two leak channels are
// fixed at different layers.
static const char* kCompileUnit __attribute__((used)) = __FILE__;

int main(int argc, char** argv) {
    Verilated::commandArgs(argc, argv);
    Vtop* dut = new Vtop;
    dut->clk = 0;
    dut->a = 41;
    dut->eval();
    dut->clk = 1;
    dut->eval();
    printf("SMOKE s=%d\n", dut->s);
    delete dut;
    return 0;
}
