#!/usr/bin/env bash
set -uo pipefail
ROOT=$(cd "$(dirname "$0")" && pwd)
TMP=$(mktemp -d)
trap 'rm -rf "$TMP"' EXIT
failures=0

copy_sources() {
  mkdir -p "$1"
  cp "$ROOT"/{Makefile,run.sh,check.mjs,fsm.sv,tb.sv,sim_main.cpp} "$1/"
}

mkdir -p "$TMP/sva"
copy_sources "$TMP/sva"
make -s -C "$TMP/sva" run >"$TMP/sva/run.log" 2>&1
sva_rc=$?
sva_passes=$(grep -c '^VERILATOR_RECOVER raw=[4-7] state=0 busy=0 done=0$' "$TMP/sva/run.log" || true)
if [[ $sva_rc -ne 0 || $sva_passes -ne 4 ]] || ! grep -F 'VERILATOR_SVA_PASS scenarios=4 settled=4' "$TMP/sva/run.log" >/dev/null; then
  printf 'FAIL: expected four settled SVA scenarios, exit=%d recoveries=%d\n' "$sva_rc" "$sva_passes" >&2
  failures=$((failures + 1))
else
  printf 'PASS: four SVA consequents settled\n'
fi
if ! grep -F 'SVA_NEGATIVE_PASS expected_exit=1 diagnostic=SVA_RECOVERY_FAILED' "$TMP/sva/run.log" >/dev/null; then
  printf 'FAIL: SVA-specific negative control is missing\n' >&2
  failures=$((failures + 1))
fi

mkdir -p "$TMP/output"
copy_sources "$TMP/output"
perl -0pi -e 's/      default:   begin busy = 1\x27b0; done = 1\x27b0; end/      IDLE:      begin busy = 1\x27b0; done = 1\x27b0; end\n      default:   begin busy = 1\x27b0; done = (state == 3\x27d4); end/' "$TMP/output/fsm.sv"
(
  cd "$TMP/output" && iverilog -g2012 -s tb -o output.vvp fsm.sv tb.sv && vvp output.vvp >output.log 2>&1
)
output_rc=$?
if [[ $output_rc -eq 0 ]]; then
  printf 'FAIL: CAST4 illegal-cycle done=1 escaped the testbench\n' >&2
  failures=$((failures + 1))
elif ! grep -F 'MISMATCH check=cast_done_safe' "$TMP/output/output.log" >/dev/null; then
  printf 'FAIL: output fault failed without the exact cast_done_safe diagnostic\n' >&2
  failures=$((failures + 1))
else
  printf 'PASS: illegal-cycle done fault is bound to cast_done_safe\n'
fi

mkdir -p "$TMP/truncated"
copy_sources "$TMP/truncated"
perl -0pi -e 's/(node "\$ROOT\/check.mjs" "\$BUILD\/fault\/results.csv" fault \|\| exit 1\n)/$1: > "\$BUILD\/fault\/vvp.log"\n/' "$TMP/truncated/run.sh"
make -s -C "$TMP/truncated" run >"$TMP/truncated/run.log" 2>&1
truncate_rc=$?
if [[ $truncate_rc -eq 0 ]]; then
  printf 'FAIL: empty fault vvp.log still passed\n' >&2
  failures=$((failures + 1))
elif ! grep -F 'FAULT_LOG_FAIL' "$TMP/truncated/run.log" >/dev/null; then
  printf 'FAIL: truncated log was rejected without FAULT_LOG_FAIL\n' >&2
  failures=$((failures + 1))
else
  printf 'PASS: truncated fault log is rejected\n'
fi

if [[ $failures -ne 0 ]]; then
  printf 'FAIL: evidence_guard_failures=%d\n' "$failures" >&2
  exit 1
fi
printf 'PASS: SVA settlement, illegal-cycle outputs, and exact fault logs are enforced\n'
