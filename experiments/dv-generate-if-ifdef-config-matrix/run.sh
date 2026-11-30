#!/usr/bin/env bash
set -euo pipefail

cd "$(dirname "$0")"
rm -rf logs
mkdir -p logs

run_case() {
  local name="$1"
  local use_add="$2"
  local mask_flag="$3"
  local macro_arg=""
  if [[ "$mask_flag" == "1" ]]; then
    macro_arg="-DCFG_MASK_A"
  fi

  iverilog -g2012 -E -o "logs/${name}.pp.sv" $macro_arg \
    config_top.sv tb_config.sv >"logs/${name}.preprocess.log" 2>&1
  set +e
  iverilog -g2012 -Wall -s tb_config -Ptb_config.USE_ADD="$use_add" \
    $macro_arg -o "logs/${name}.vvp" config_top.sv tb_config.sv \
    >"logs/${name}.compile.log" 2>&1
  local compile_rc=$?
  set -e
  printf '%s\n' "$compile_rc" >"logs/${name}.compile.exit"
  if [[ "$compile_rc" -ne 0 ]]; then
    printf 'COMPILE_FAIL case=%s status=%s\n' "$name" "$compile_rc"
    return "$compile_rc"
  fi

  set +e
  vvp "logs/${name}.vvp" "+OUT=logs/${name}.csv" >"logs/${name}.run.log" 2>&1
  local run_rc=$?
  set -e
  printf '%s\n' "$run_rc" >"logs/${name}.run.exit"
  if [[ "$run_rc" -ne 0 ]]; then
    printf 'RUN_FAIL case=%s status=%s\n' "$name" "$run_rc"
    return "$run_rc"
  fi
  grep -E 'ELAB_CORE|PREPROCESS_MASK|SIM_DONE' "logs/${name}.run.log"
  printf 'RAW_EXIT case=%s compile=%s run=%s\n' "$name" "$compile_rc" "$run_rc"
}

run_case p0m0 0 0
run_case p1m0 1 0
run_case p0m1 0 1
run_case p1m1 1 1

set +e
iverilog -g2012 -Wall -s tb_config -Ptb_config.USE_ADD=1 -DCFG_MASK_A \
  -DCFG_UNKNOWN_CORE -o logs/negative.vvp config_top.sv tb_config.sv \
  >logs/negative.compile.log 2>&1
negative_rc=$?
set -e
printf '%s\n' "$negative_rc" >logs/negative.compile.exit
if [[ "$negative_rc" -eq 0 ]]; then
  printf 'NEGATIVE_FAIL expected nonzero compile status\n'
  exit 1
fi
if ! grep -F 'Unknown module type: unknown_config_core' logs/negative.compile.log >/dev/null; then
  printf 'NEGATIVE_FAIL expected unknown_config_core diagnostic\n'
  exit 1
fi
printf 'NEGATIVE_EXPECTED status=%s diagnostic="Unknown module type: unknown_config_core"\n' "$negative_rc"
grep -F 'Unknown module type: unknown_config_core' logs/negative.compile.log

run_case recovery 1 1
cmp logs/p1m1.csv logs/recovery.csv
node validate_results.mjs
printf 'ALL_PASS positive=4 negative=1 recovery=1\n'
