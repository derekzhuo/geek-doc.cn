#include "Vverilator_baseline_wrapper.h"
#include "verilated.h"
#include "verilated_vcd_c.h"

#include <fstream>
#include <iostream>
#include <string>

int main(int argc, char** argv) {
    VerilatedContext context;
    context.commandArgs(argc, argv);
    context.traceEverOn(true);
    std::string csv_path = "results/verilator_single_driver.csv";
    std::string vcd_path = "results/verilator_single_driver.vcd";
    for (int i = 1; i < argc; ++i) {
        const std::string arg = argv[i];
        if (arg.rfind("+CSV=", 0) == 0) csv_path = arg.substr(5);
        if (arg.rfind("+VCD=", 0) == 0) vcd_path = arg.substr(5);
    }

    Vverilator_baseline_wrapper top{&context};
    VerilatedVcdC trace;
    top.trace(&trace, 5);
    trace.open(vcd_path.c_str());
    std::ofstream csv(csv_path);
    csv << "vector,a,b,cont_y,proc_y,resolved_y,undriven_y\n";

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
            << int(top.cont_y) << ',' << int(top.proc_y) << ','
            << int(top.resolved_y) << ',' << int(top.undriven_y) << '\n';
        if (top.cont_y != expected || top.proc_y != expected || top.undriven_y != 0) {
            ++errors;
            std::cout << "FAIL verilator_vector=" << (i + 1) << '\n';
        } else {
            std::cout << "PASS verilator_vector=" << (i + 1)
                      << " a=" << vectors[i][0] << " b=" << vectors[i][1]
                      << " cont=" << int(top.cont_y) << " proc=" << int(top.proc_y)
                      << " resolved=" << int(top.resolved_y)
                      << " undriven=" << int(top.undriven_y) << '\n';
        }
    }
    csv.close();
    trace.close();
    top.final();
    std::cout << "VERILATOR_BASELINE_SUMMARY vectors=4 errors=" << errors
              << " semantics=two_state x_initial=0\n";
    return errors == 0 ? 0 : 1;
}
