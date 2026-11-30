#include "Venum_fsm.h"
#include "verilated.h"
#include <cstdio>

static void tick(Venum_fsm& top) {
  top.clk = 0; top.eval();
  top.clk = 1; top.eval();
}

int main(int argc, char** argv) {
  Verilated::commandArgs(argc, argv);
  Venum_fsm top;
  top.advance = 1;
  top.inject_valid = 0;
  top.inject_value = 0;
  top.rst_n = 0;
  tick(top); tick(top);
  top.rst_n = 1;
  for (int raw = 4; raw < 8; ++raw) {
    top.inject_valid = 1;
    top.inject_value = raw;
    tick(top);
    std::printf("VERILATOR_CAST raw=%d state=%d\n", raw, top.state_o);
    if (top.state_o != raw) return 1;
    top.inject_valid = 0;
    tick(top);
    std::printf("VERILATOR_RECOVER raw=%d state=%d busy=%d done=%d\n",
                raw, top.state_o, top.busy, top.done);
#ifndef EXPECT_SVA_FAILURE
    if (top.state_o != 0 || top.busy || top.done) return 1;
#endif
  }
  tick(top);
  top.final();
#ifndef EXPECT_SVA_FAILURE
  std::puts("VERILATOR_SVA_PASS scenarios=4 settled=4");
#endif
  return 0;
}
