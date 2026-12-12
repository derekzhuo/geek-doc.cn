#include <cstdio>
#include <cstdlib>
#include <string>

#include "Vtrace_runtime_core.h"
#include "verilated.h"

#if defined(TRACE_VCD)
#include "verilated_vcd_c.h"
static VerilatedVcdC* tfp = nullptr;
#elif defined(TRACE_FST)
#include "verilated_fst_c.h"
static VerilatedFstC* tfp = nullptr;
#endif

static vluint64_t main_time = 0;
static constexpr int LANES = 6;

int main(int argc, char** argv) {
    Verilated::commandArgs(argc, argv);

    long cycles = 300000;
    std::string trace_path;
    for (int i = 1; i < argc; ++i) {
        std::string arg = argv[i];
        if (arg == "--cycles" && i + 1 < argc) cycles = std::atol(argv[++i]);
        if (arg == "--trace" && i + 1 < argc) trace_path = argv[++i];
    }

    Vtrace_runtime_core* dut = new Vtrace_runtime_core;
    dut->rst_n = 0;
    dut->enable = 0;

#if defined(TRACE_VCD)
    if (trace_path.empty()) {
        std::fprintf(stderr, "VCD build requires --trace PATH\n");
        return 2;
    }
    Verilated::traceEverOn(true);
    tfp = new VerilatedVcdC;
    dut->trace(tfp, 99);
    tfp->open(trace_path.c_str());
#elif defined(TRACE_FST)
    if (trace_path.empty()) {
        std::fprintf(stderr, "FST build requires --trace PATH\n");
        return 2;
    }
    Verilated::traceEverOn(true);
    tfp = new VerilatedFstC;
    dut->trace(tfp, 99);
    tfp->open(trace_path.c_str());
#endif

    auto tick = [&](bool drive_enable) {
        dut->clk = 0;
        dut->enable = drive_enable ? 1 : 0;
        dut->eval();
#if defined(TRACE_VCD) || defined(TRACE_FST)
        tfp->dump(main_time);
#endif
        main_time += 5;
        dut->clk = 1;
        dut->eval();
#if defined(TRACE_VCD) || defined(TRACE_FST)
        tfp->dump(main_time);
#endif
        main_time += 5;
    };

    for (int i = 0; i < 4; ++i) tick(false);
    dut->rst_n = 1;
    for (long c = 0; c < cycles; ++c) tick(true);

#if defined(TRACE_VCD) || defined(TRACE_FST)
    tfp->close();
#endif

    unsigned long long total = 0;
    for (int i = 0; i < LANES; ++i) {
        std::printf("lane[%d] valid=%u data=0x%06x checksum=0x%08lx\n", i,
                    dut->valid[i], dut->data[i],
                    static_cast<unsigned long>(dut->checksum[i]));
        total += dut->checksum[i];
    }
    std::printf("cycles=%ld signature=0x%08llx\n", cycles,
                total ^ static_cast<unsigned long long>(cycles));

    delete dut;
    return 0;
}
