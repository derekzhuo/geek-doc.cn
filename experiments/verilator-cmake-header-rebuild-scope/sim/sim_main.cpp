// Deterministic testbench shared by sim_a and sim_b.
// Each target selects its generated header and printed name through macros
// so both executables reuse this single translation unit.
#include <cstdint>
#include <iostream>

#if defined(USE_TOP_A)
#include "Vtop_a.h"
using Vtop = Vtop_a;
#elif defined(USE_TOP_B)
#include "Vtop_b.h"
using Vtop = Vtop_b;
#else
#error "Define USE_TOP_A or USE_TOP_B on the target"
#endif

#ifndef SIM_NAME
#error "SIM_NAME must be defined by the target"
#endif

#define VH_STR_(x) #x
#define VH_STR(x) VH_STR_(x)

static constexpr int kCycles = 24;

int main(int argc, char** argv) {
  (void)argc;
  (void)argv;
  Vtop dut;
  dut.rst_n = 0;
  dut.clk = 0;
  dut.x = 0;

  std::uint64_t checksum = 0;
  for (int cycle = 0; cycle < kCycles; ++cycle) {
    dut.clk = 0;
    dut.eval();
    dut.clk = 1;
    if (cycle == 2) dut.rst_n = 1;
    if (dut.rst_n) dut.x = static_cast<unsigned char>((cycle * 7 + 3) & 0xFF);
    dut.eval();
    checksum = (checksum << 1) ^ static_cast<std::uint64_t>(dut.y)
             ^ static_cast<std::uint64_t>(dut.state);
  }

  std::cout << VH_STR(SIM_NAME) << " cycles=" << kCycles
            << " checksum=0x" << std::hex << checksum << std::dec << '\n';
  return 0;
}
