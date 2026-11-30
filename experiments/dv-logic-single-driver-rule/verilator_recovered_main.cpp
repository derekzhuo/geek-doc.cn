#include "Vverilator_recovered_wrapper.h"
#include "verilated.h"
#include "verilated_vcd_c.h"

#include <fstream>
#include <iostream>
#include <string>

int main(int argc, char** argv) {
    VerilatedContext context;
    context.commandArgs(argc, argv);
    context.traceEverOn(true);
    std::string csv_path = "results/verilator_recovered.csv";
    std::string vcd_path = "results/verilator_recovered.vcd";
    for (int i = 1; i < argc; ++i) {
        const std::string arg = argv[i];
        if (arg.rfind("+CSV=", 0) == 0) csv_path = arg.substr(5);
        if (arg.rfind("+VCD=", 0) == 0) vcd_path = arg.substr(5);
    }

    Vverilator_recovered_wrapper top{&context};
    VerilatedVcdC trace;
    top.trace(&trace, 5);
    trace.open(vcd_path.c_str());
    std::ofstream csv(csv_path);
    csv << "vector,a,b,dual_y,mixed_y\n";

    constexpr int vectors[4][2] = {{0, 0}, {0, 1}, {1, 0}, {1, 1}};
    int errors = 0;
    for (int i = 0; i < 4; ++i) {
        top.a = vectors[i][0];
        top.b = vectors[i][1];
        top.eval();
        context.timeInc(1);
        trace.dump(context.time());
        const int expected = vectors[i][0] ^ vectors[i][1];
        csv << (i + 1) << ',' << vectors[i][0] << ',' << vectors[i][1] << ','
            << int(top.dual_y) << ',' << int(top.mixed_y) << '\n';
        if (top.dual_y != expected || top.mixed_y != expected) {
            ++errors;
            std::cout << "FAIL verilator_recovered_vector=" << (i + 1) << '\n';
        } else {
            std::cout << "PASS verilator_recovered_vector=" << (i + 1)
                      << " a=" << vectors[i][0] << " b=" << vectors[i][1]
                      << " dual=" << int(top.dual_y) << " mixed=" << int(top.mixed_y) << '\n';
        }
    }
    csv.close();
    trace.close();
    top.final();
    std::cout << "VERILATOR_RECOVERY_SUMMARY vectors=4 errors=" << errors << '\n';
    return errors == 0 ? 0 : 1;
}
