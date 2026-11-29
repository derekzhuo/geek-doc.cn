#!/usr/bin/env bash
set -u

ROOT="$(CDPATH= cd -- "$(dirname -- "$0")" && pwd)"
cd "$ROOT" || exit 2
rm -rf build results
mkdir -p build results

echo '$ bash run.sh'
echo "COMPILE iverilog -g2012 -Wall -s safe_fsm_watchdog_tb -o build/safe_fsm_watchdog.vvp rtl/safe_fsm_watchdog.sv tb/safe_fsm_watchdog_tb.sv"
iverilog -g2012 -Wall -s safe_fsm_watchdog_tb \
  -o build/safe_fsm_watchdog.vvp \
  rtl/safe_fsm_watchdog.sv tb/safe_fsm_watchdog_tb.sv
compile_rc=$?
echo "COMPILE_EXIT $compile_rc"
if [ "$compile_rc" -ne 0 ]; then
  exit "$compile_rc"
fi

run_case() {
  name="$1"
  echo "RUN $name: vvp build/safe_fsm_watchdog.vvp +CASE=$name +CSV=results/$name.csv +VCD=results/$name.vcd"
  vvp build/safe_fsm_watchdog.vvp \
    "+CASE=$name" "+CSV=results/$name.csv" "+VCD=results/$name.vcd" \
    > "results/$name.out" 2>&1
  rc=$?
  cat "results/$name.out"
  echo "RAW_VVP_EXIT $name $rc"
  LAST_RC="$rc"
  return 0
}

run_case normal
normal_rc="$LAST_RC"
run_case fault
fault_rc="$LAST_RC"
run_case recovery
recovery_rc="$LAST_RC"

echo "CHECK node checker.mjs --results results --normal-rc $normal_rc --fault-rc $fault_rc --recovery-rc $recovery_rc"
node checker.mjs --results results \
  --normal-rc "$normal_rc" --fault-rc "$fault_rc" --recovery-rc "$recovery_rc"
checker_rc=$?
echo "CHECKER_EXIT $checker_rc"
exit "$checker_rc"
