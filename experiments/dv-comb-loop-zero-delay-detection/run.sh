#!/usr/bin/env bash
set -uo pipefail

ROOT="$(cd "$(dirname "$0")" && pwd)"
BUILD="$ROOT/build"
RESULTS="$ROOT/results"
rm -rf "$BUILD"
mkdir -p "$BUILD" "$RESULTS"
cd "$ROOT"

fail() {
    printf 'RUN_FAIL %s\n' "$1"
    exit 1
}

printf 'TOOL %s\n' "$(iverilog -V 2>&1 | sed -n '1p')"
printf 'TOOL %s\n' "$(yosys -V)"
printf 'TOOL %s\n' "$(verilator --version)"
printf 'TOOL %s\n' "$(python3 --version)"

for name in zero cut delayed gated_ring; do
    case "$name" in
        zero) rtl=loop_zero ;;
        cut) rtl=loop_cut ;;
        delayed) rtl=loop_delayed ;;
        gated_ring) rtl=gated_ring ;;
    esac
    printf 'COMPILE name=%s top=tb_%s\n' "$name" "$name"
    iverilog -g2012 -s "tb_$name" -o "$BUILD/$name.vvp" \
        "$ROOT/rtl/$rtl.sv" "$ROOT/tb/tb_$name.sv" || fail "compile $name"
done

# Deliberate failure injection: the zero-delay loop must hit the wall-clock bound.
printf 'RUN zero expected_exit=124 bound_seconds=1.0\n'
python3 scripts/bounded_vvp.py 1.0 "$BUILD/zero.vvp" "$RESULTS/zero.log"
zero_rc=$?
printf '%s\n' "$zero_rc" > "$RESULTS/zero.rc"
printf 'EXIT zero=%s\n' "$zero_rc"
[ "$zero_rc" -eq 124 ] || fail "zero loop must time out, not exit $zero_rc"

run_good() {
    local name=$1
    local suffix=${2:-}
    vvp "$BUILD/$name.vvp" > "$RESULTS/$name$suffix.log" 2>&1
    local rc=$?
    if [ -z "$suffix" ]; then
        printf '%s\n' "$rc" > "$RESULTS/$name.rc"
    fi
    cat "$RESULTS/$name$suffix.log"
    printf 'EXIT %s%s=%s\n' "$name" "$suffix" "$rc"
    [ "$rc" -eq 0 ] || fail "$name$suffix simulation"
}

# Delayed and gated loops advance time; the cut loop is the recovery negative control.
for name in delayed gated_ring cut; do
    printf 'RUN %s expected_exit=0\n' "$name"
    run_good "$name"
done

printf 'STATIC yosys_zero expected_scc=1\n'
yosys -p "read_verilog -sv rtl/loop_zero.sv; hierarchy -check -top loop_zero; check; scc -expect 1" \
    > "$RESULTS/yosys-zero.log" 2>&1 || fail "Yosys zero SCC"
grep -E 'Couldn.t topologically sort|Warning:|Found [01] SCCs' "$RESULTS/yosys-zero.log"
printf 'STATIC yosys_zero_post_proc expected_scc=0\n'
yosys -p "read_verilog -sv rtl/loop_zero.sv; hierarchy -check -top loop_zero; proc; scc -expect 0" \
    > "$RESULTS/yosys-zero-post-proc.log" 2>&1 || fail "Yosys post-proc boundary"
grep -E 'Couldn.t topologically sort|Found [01] SCCs' "$RESULTS/yosys-zero-post-proc.log"
printf 'STATIC yosys_cut expected_scc=0\n'
yosys -p "read_verilog -sv rtl/loop_cut.sv; hierarchy -check -top loop_cut; check; scc -expect 0" \
    > "$RESULTS/yosys-cut.log" 2>&1 || fail "Yosys cut SCC"
grep -E 'Found [01] SCCs' "$RESULTS/yosys-cut.log"

printf 'STATIC verilator_zero expected=UNOPTFLAT\n'
verilator --lint-only --timing -Wall -Wno-fatal rtl/loop_zero.sv \
    > "$RESULTS/verilator-zero.log" 2>&1 || fail "Verilator zero lint"
grep -m1 '%Warning-UNOPTFLAT:' "$RESULTS/verilator-zero.log" || fail "UNOPTFLAT absent"
printf 'STATIC verilator_cut expected=no_UNOPTFLAT\n'
verilator --lint-only --timing -Wall -Wno-fatal rtl/loop_cut.sv \
    > "$RESULTS/verilator-cut.log" 2>&1 || fail "Verilator cut lint"

# Restore the original passing circuits and rerun every non-hanging simulation.
for name in delayed gated_ring cut; do
    printf 'RERUN %s expected_exit=0\n' "$name"
    run_good "$name" "-rerun"
done

python3 scripts/check_results.py || fail "independent expected results"
printf 'RUN_SUMMARY zero=124 delayed=0 gated_ring=0 cut=0 rerun=identical status=PASS\n'
