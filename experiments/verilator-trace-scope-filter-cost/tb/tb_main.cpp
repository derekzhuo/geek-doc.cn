#include <cstdint>
#include <cstdio>
#include <cstdlib>
#include <string>

#include "Vfault_alu.h"
#include "verilated.h"
#ifdef TRACE_VCD
#include "verilated_vcd_c.h"
#endif

static const vluint64_t DEFAULT_CYCLES = 50000;

// 黄金模型：与 INJECT_FAULT=0 的 alu_pipe 数据通路逐拍等价。
struct Golden {
    uint16_t s2 = 0, carry = 0;
    uint32_t acc = 0;
    void kick(uint16_t /*din*/) {
        acc += static_cast<uint32_t>(s2) + static_cast<uint32_t>(carry);
        s2 = 0; carry = 0;  // 占位，下面按真实顺序更新
    }
};

int main(int argc, char** argv) {
    vluint64_t cycles = DEFAULT_CYCLES;
    std::string vcd_path;
    for (int i = 1; i < argc; ++i) {
        std::string a = argv[i];
        if (a == "--cycles" && i + 1 < argc) cycles = std::atoll(argv[++i]);
        else if (a == "--vcd" && i + 1 < argc) vcd_path = argv[++i];
    }

    Verilated::commandArgs(argc, argv);
    Vfault_alu* dut = new Vfault_alu;

#ifdef TRACE_VCD
    VerilatedVcdC* tfp = nullptr;
    if (!vcd_path.empty()) {
        Verilated::traceEverOn(true);
        tfp = new VerilatedVcdC;
        dut->trace(tfp, 99);
        tfp->open(vcd_path.c_str());
    }
#endif

    dut->rst_n = 0;
    dut->valid_in = 0;
    dut->data_in = 0;
    dut->clk = 0; dut->eval();
#ifdef TRACE_VCD
    if (tfp) tfp->dump(0);
#endif

    // C++ 侧镜像 FSM 与数据通路（无故障版本）
    enum gstate_t { G_FETCH, G_EXEC, G_RESP };
    gstate_t gs = G_FETCH;
    uint16_t g_s2 = 0, g_carry = 0, g_din = 0;
    uint32_t g_acc = 0;

    uint16_t lfsr = 0xACE1;
    uint64_t fold = 0;
    vluint64_t first_mismatch = 0;
    vluint64_t mismatch_count = 0;
    vluint64_t out_count = 0;

    for (vluint64_t i = 0; i < cycles; ++i) {
        dut->rst_n = (i >= 4) ? 1 : 0;
        bool valid = false;
        uint16_t din = 0;
        if (i >= 4) {
            lfsr = (lfsr >> 1) ^ (-(lfsr & 1u) & 0xB400u);
            valid = (lfsr & 0x7u) != 0;
            din = lfsr ^ static_cast<uint16_t>(i);
            dut->valid_in = valid ? 1 : 0;
            dut->data_in = din;
        }

        // 黄金模型状态推进（与 RTL FSM 同构）
        if (i >= 4) {
            switch (gs) {
                case G_FETCH: if (valid) { g_din = din; gs = G_EXEC; } break;
                case G_EXEC:
                    g_acc += static_cast<uint32_t>(g_s2) + static_cast<uint32_t>(g_carry);
                    g_s2 = g_din + 0x0101u;
                    g_carry = g_din ^ 0xA5A5u;
                    gs = G_RESP;
                    break;
                case G_RESP: gs = G_FETCH; break;
            }
        }

        dut->clk = 1; dut->eval();
#ifdef TRACE_VCD
        if (tfp) tfp->dump(i * 2 + 1);
#endif
        dut->clk = 0; dut->eval();
#ifdef TRACE_VCD
        if (tfp) tfp->dump(i * 2 + 2);
#endif

        if (dut->valid_out) {
            ++out_count;
            uint16_t expected = static_cast<uint16_t>(g_acc);
            fold ^= static_cast<uint64_t>(dut->data_out) * 0x9E3779B97F4A7C15ULL;
            fold = (fold << 7) | (fold >> 57);
            if (dut->data_out != expected) {
                ++mismatch_count;
                if (first_mismatch == 0) first_mismatch = i + 1;
            }
        }
    }

#ifdef TRACE_VCD
    if (tfp) { tfp->close(); delete tfp; }
#endif
    printf("cycles=%llu outputs=%llu mismatches=%llu first_mismatch_cycle=%llu signature=0x%016llx\n",
           (unsigned long long)cycles, (unsigned long long)out_count,
           (unsigned long long)mismatch_count, (unsigned long long)first_mismatch,
           (unsigned long long)fold);
    delete dut;
    return 0;
}
