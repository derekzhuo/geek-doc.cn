// C++ driver: 2000 cycles of stimulus, outputs folded into one checksum.
#include "Vtop.h"
#include "verilated.h"
#include "verilated_vcd_c.h"

#include "checker.hpp"
#include "dpi_bank0.hh"
#include "dpi_bank1.hh"
#include "dpi_bank2.hh"

#include <cstdint>
#include <cstdio>

static constexpr int kRounds = 2000;

static std::uint32_t xorshift32(std::uint32_t& state) {
    state ^= state << 13;
    state ^= state >> 17;
    state ^= state << 5;
    return state;
}

int main(int argc, char** argv) {
    Verilated::commandArgs(argc, argv);
    Vtop* dut = new Vtop;
    Verilated::traceEverOn(true);

    std::uint32_t rng = 20261210u;
    std::int64_t checksum = 0x12345678abcdef01LL;
    std::uint32_t last_out = 0;

    dut->rst_n = 0;
    dut->clk = 0;
    for (int i = 0; i < 4; ++i) {
        dut->clk = !dut->clk;
        dut->eval();
    }
    dut->rst_n = 1;

    for (int round = 0; round < kRounds; ++round) {
        std::uint32_t a = xorshift32(rng);
        std::uint32_t b = xorshift32(rng);
        dut->a = a;
        dut->b = b;
        dut->op = static_cast<std::uint8_t>(round & 0x7);
        dut->we = (round & 1);
        dut->waddr = static_cast<std::uint8_t>(round & 0xf);
        dut->raddr = static_cast<std::uint8_t>((round >> 2) & 0xf);
        dut->wr_en = (round % 3 != 0);
        dut->rd_en = (round % 2 == 0);
        dut->go = (round == 0);
        dut->done_phase = (round == kRounds - 1);

        dut->clk = 0;
        dut->eval();
        dut->clk = 1;
        dut->eval();

        checksum ^= static_cast<std::int64_t>(dut->alu_y) << (round & 31);
        checksum += static_cast<std::int64_t>(dut->rf_rdata);
        checksum ^= static_cast<std::int64_t>(dut->fifo_rdata);
        checksum = checker_step(checksum, round);
        if (dut->phase_done) checksum += 0x9e3779b97f4a7c15LL;
        last_out = dut->alu_y;
    }

    // Touch every DPI bank so all six objects are part of the link, and fold
    // their results into the checksum so a broken implementation cannot hide.
    checksum ^= static_cast<std::int64_t>(
        dpi_bank0_mix(static_cast<int>(rng), 7));
    checksum ^= static_cast<std::int64_t>(dpi_bank1_jitter(11)) << 8;
    checksum ^= static_cast<std::int64_t>(dpi_bank2_format_len(0xCAFE)) << 16;
    checksum ^= checker_dpi_selftest();

    std::printf("cycles=%d checksum=0x%016llx last_out=0x%08x\n",
                kRounds,
                static_cast<unsigned long long>(checksum),
                static_cast<unsigned>(last_out));
    delete dut;
    return 0;
}
