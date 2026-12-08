#!/usr/bin/env bash
# Compare full VCD dump, fixed failure window and trigger-gated
# windows (on-time / too early / too late) against a deterministic fault.
set -euo pipefail

SRC_DIR="$(cd "$(dirname "$0")" && pwd)"
WORK="$(mktemp -d)"
trap 'rm -rf "$WORK"' EXIT

iverilog -g2012 -o "$WORK/sim.vvp" \
    "$SRC_DIR/rtl/counter_dut.v" "$SRC_DIR/tb/tb_window.v"

MATRIX="$SRC_DIR/matrix.tsv"
printf 'mode\tvcd_bytes\tfirst_ts\tlast_ts\tcovers_fail\tfail_detected\telapsed_ms\tsha256\n' >"$MATRIX"

# VCD time unit is 1ps (timescale 1ns/1ps); fault injection at cycle 2000 -> 20000ns -> 20000000ps.
FAIL_TS=20000000

run_mode() {
    local mode=$1 trig=$2
    local vcd="$WORK/${mode}.vcd"
    local log="$WORK/${mode}.log"
    local t0 t1 elapsed
    t0=$(date +%s%3N)
    vvp "$WORK/sim.vvp" \
        "+MODE=${mode}" "+VCD=${vcd}" \
        +TOTAL=3000 +FAIL=2000 "+TRIG=${trig}" +WINDOW=200 \
        >"$log"
    t1=$(date +%s%3N)
    elapsed=$((t1 - t0))

    local bytes first_last first_ts last_ts covers detected sha
    bytes=$(wc -c <"$vcd" | tr -d ' ')
    first_last=$(awk '/^#[0-9]/{v=substr($0,2); if(first=="")first=v; last=v} END{print first, last}' "$vcd")
    first_ts=${first_last% *}
    last_ts=${first_last#* }
    covers=$(awk -v t="#$FAIL_TS" '$0==t{f=1} END{print f+0}' "$vcd")
    if grep -q 'MARK fail_detected=1' "$log"; then detected=1; else detected=0; fi
    sha=$(sha256sum "$vcd" | awk '{print substr($1,1,12)}')

    printf '%s\t%s\t%s\t%s\t%s\t%s\t%s\t%s\n' \
        "$mode" "$bytes" "$first_ts" "$last_ts" "$covers" "$detected" "$elapsed" "$sha" \
        >>"$MATRIX"
    echo "MARK $mode vcd_bytes=$bytes first_ts=$first_ts last_ts=$last_ts covers_fail=$covers fail_detected=$detected elapsed_ms=$elapsed sha256=$sha" >&2
    grep -E 'INFO|MARK' "$log" >&2
}

run_mode full 0
run_mode fixed 0
run_mode trigger-on 1900
run_mode trigger-early 1000
run_mode trigger-late 2100

# Determinism: a second full run must produce the same VCD body.
# The $date header block carries wall-clock time, so strip it before comparing.
strip_date() { awk 'BEGIN{skip=0} /^\$date/{skip=1} skip&&/\$end/{skip=0;next} !skip{print}' "$1"; }
vvp "$WORK/sim.vvp" +MODE=full "+VCD=$WORK/full2.vcd" +TOTAL=3000 +FAIL=2000 +TRIG=0 +WINDOW=200 \
    >"$WORK/full2.log"
if cmp -s <(strip_date "$WORK/full.vcd") <(strip_date "$WORK/full2.vcd"); then
    echo "MARK determinism full_vcd_body_identical=yes" >&2
else
    echo "MARK determinism full_vcd_body_identical=NO" >&2
    exit 1
fi

echo "wrote $MATRIX"
