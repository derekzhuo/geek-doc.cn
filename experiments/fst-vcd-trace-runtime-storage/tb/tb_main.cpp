// 同一份测试平台：eval 循环完全相同，波形后端由编译宏选择。
//   无宏        基线，不实例化任何波形对象
//   TRACE_VCD   VerilatedVcdC 文本 VCD
//   TRACE_FST   VerilatedFstC 压缩 FST
// 三种构建 dump 层次、信号集合与时间窗一致，结束打印同一组 checksum。
#include <cstdio>
#include <cstdlib>
#include <string>

#include "Vstream_core.h"
#include "verilated.h"

#if defined(TRACE_VCD)
#include "verilated_vcd_c.h"
static VerilatedVcdC* tfp = nullptr;
#elif defined(TRACE_FST)
#include "verilated_fst_c.h"
static VerilatedFstC* tfp = nullptr;
#endif

static vluint64_t main_time = 0;
static constexpr int CHANNELS = 4;

int main(int argc, char** argv) {
    Verilated::commandArgs(argc, argv);

    long cycles = 200000;
    std::string trace_path;
    for (int i = 1; i < argc; ++i) {
        std::string arg = argv[i];
        if (arg == "--cycles" && i + 1 < argc) cycles = std::atol(argv[++i]);
        if (arg == "--trace" && i + 1 < argc)  trace_path = argv[++i];
    }

    Vstream_core* dut = new Vstream_core;
    dut->rst_n = 0;
    dut->enable = 0;

#if defined(TRACE_VCD)
    Verilated::traceEverOn(true);
    tfp = new VerilatedVcdC;
    dut->trace(tfp, 99);
    tfp->open(trace_path.c_str());
#elif defined(TRACE_FST)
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

    for (int i = 0; i < 4; ++i) tick(false);  // 复位阶段
    dut->rst_n = 1;
    for (long c = 0; c < cycles; ++c) tick(true);

#if defined(TRACE_VCD) || defined(TRACE_FST)
    tfp->close();
#endif

    unsigned long long total = 0;
    for (int i = 0; i < CHANNELS; ++i) {
        std::printf("channel[%d] valid=%u data=0x%04x checksum=0x%08lx\n", i,
                    dut->valid[i], dut->data[i],
                    static_cast<unsigned long>(dut->checksum[i]));
        total += dut->checksum[i];
    }
    std::printf("cycles=%ld signature=0x%08llx\n", cycles,
                total ^ static_cast<unsigned long long>(cycles));

    delete dut;
    return 0;
}
