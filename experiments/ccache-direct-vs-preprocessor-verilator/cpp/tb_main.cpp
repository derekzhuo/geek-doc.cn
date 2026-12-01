// C++ driver: toggles the Verilator model through GEN_ROUNDS cycles and
// folds every observed output into a 64-bit checksum for smoke comparison.
#include "Vtop.h"
#include "verilated.h"
#include "verilated_vcd_c.h"
#include "gen_params.h"
#include "checker.hpp"

#include <cstdint>
#include <cstdio>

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

    std::uint32_t rng = 20261202u;
    std::int64_t checksum = 0x12345678abcdef01LL;

    dut->rst_n = 0;
    dut->clk = 0;
    for (int i = 0; i < 4; ++i) {
        dut->clk = !dut->clk;
        dut->eval();
    }
    dut->rst_n = 1;

    for (int round = 0; round < GEN_ROUNDS; ++round) {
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
        dut->done_phase = (round == GEN_ROUNDS - 1);

        dut->clk = 0;
        dut->eval();
        dut->clk = 1;
        dut->eval();

        checksum ^= static_cast<std::int64_t>(dut->alu_y) << (round & 31);
        checksum += static_cast<std::int64_t>(dut->rf_rdata);
        checksum ^= static_cast<std::int64_t>(dut->fifo_rdata);
        checksum = checker_step(checksum, round);
        if (dut->phase_done) checksum += 0x9e3779b97f4a7c15LL;
    }

    std::printf("SMOKE CHECKSUM=0x%016lx GEN_STEP=%d GEN_ROUNDS=%d\n",
                static_cast<unsigned long>(checksum), GEN_STEP, GEN_ROUNDS);

    delete dut;
    return 0;
}
