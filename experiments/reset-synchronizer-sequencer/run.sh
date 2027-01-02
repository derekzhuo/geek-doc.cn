#!/usr/bin/env bash
# reset-synchronizer-sequencer repro runner
# iverilog/vvp (4 modes) -> verilator lint -> yosys check/stat
set -e
cd "$(dirname "$0")"
mkdir -p results

echo "===== PHASE A: ordered release ORDER=0 (cpu->bus->per) ====="
iverilog -g2001 -Ptb_reset_sequencer.MODE=0 -o results/sim_m0 rtl/reset_sequencer.v tb/tb_reset_sequencer.v
vvp results/sim_m0 | tee results/out_m0.log

echo "===== PHASE B: ordered release ORDER=1 (per->bus->cpu) ====="
iverilog -g2001 -Ptb_reset_sequencer.MODE=1 -o results/sim_m1 rtl/reset_sequencer.v tb/tb_reset_sequencer.v
vvp results/sim_m1 | tee results/out_m1.log

echo "===== PHASE C: runtime partial reset ====="
iverilog -g2001 -Ptb_reset_sequencer.MODE=2 -o results/sim_m2 rtl/reset_sequencer.v tb/tb_reset_sequencer.v
vvp results/sim_m2 | tee results/out_m2.log

echo "===== PHASE D: violation injection (MUTANT) ====="
iverilog -g2001 -Ptb_reset_sequencer.MODE=3 -o results/sim_m3 rtl/reset_sequencer.v tb/tb_reset_sequencer.v
vvp results/sim_m3 | tee results/out_m3.log

echo "===== PHASE E: verilator lint ====="
verilator --lint-only -Wall -Wno-fatal -GGAP=4 --top-module reset_sequencer rtl/reset_sequencer.v 2>&1 | tee results/lint.log
echo "verilator_lint_exit=$?"

echo "===== PHASE F: yosys check/stat ====="
yosys -p "read_verilog rtl/reset_sequencer.v; hierarchy -top reset_sequencer; proc; opt; check -assert; stat" 2>&1 | tee results/yosys.log | tail -30

echo "===== SUMMARY ====="
grep -hE "^(PHASE|TB_DONE|RESULT)" results/out_m*.log
echo "run1 complete: see results/"
