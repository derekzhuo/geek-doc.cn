#!/usr/bin/env bash
set -u
mkdir -p build results
rm -f results/status.tsv results/*.compile.log results/*.sim.log
printf 'case\tcompile_rc\tsim_rc\n' > results/status.tsv

run_case() {
  local name="$1" width="$2" depth="$3" addr_width="$4"
  local compile_rc sim_rc
  printf '+ iverilog -g2012 -Wall -s tb -Ptb.W=%s -Ptb.DEPTH=%s -Ptb.ADDR_W=%s -o build/%s.vvp param_mem.sv tb_param_mem.sv\n' \
    "$width" "$depth" "$addr_width" "$name"
  iverilog -g2012 -Wall -s tb -Ptb.W="$width" -Ptb.DEPTH="$depth" -Ptb.ADDR_W="$addr_width" \
    -o "build/$name.vvp" param_mem.sv tb_param_mem.sv >"results/$name.compile.log" 2>&1
  compile_rc=$?
  cat "results/$name.compile.log"
  printf 'COMPILE_EXIT[%s]=%d\n' "$name" "$compile_rc"
  if [ "$compile_rc" -eq 0 ]; then
    printf '+ vvp build/%s.vvp\n' "$name"
    vvp "build/$name.vvp" >"results/$name.sim.log" 2>&1
    sim_rc=$?
    cat "results/$name.sim.log"
    printf 'SIM_EXIT[%s]=%d\n' "$name" "$sim_rc"
    printf '%s\t%d\t%d\n' "$name" "$compile_rc" "$sim_rc" >> results/status.tsv
  else
    printf '%s\t%d\tNA\n' "$name" "$compile_rc" >> results/status.tsv
  fi
}

run_case w1_d4_a2 1 4 2
run_case depth1_w8_a1 8 1 1
run_case nonpow_d3_a2 4 3 2
run_case nonpow_d3_a3 4 3 3
run_case nonpow_d5_a3 4 5 3
run_case zero_w 0 4 2
run_case zero_depth 8 0 1
run_case zero_addr 8 1 0
run_case nonpow_short 4 3 1
run_case capacity_short 4 5 2

printf '+ node validate_results.mjs results\n'
node validate_results.mjs results
