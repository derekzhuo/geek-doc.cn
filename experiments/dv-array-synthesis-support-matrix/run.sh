#!/usr/bin/env bash
set -uo pipefail

ROOT="$(cd "$(dirname "$0")" && pwd)"
cd "$ROOT" || exit 2
rm -rf build results
mkdir -p build results/tools
MAIN_LOG="$ROOT/results/tool.log"
: > "$MAIN_LOG"

note() {
    printf '%s\n' "$*" | tee -a "$MAIN_LOG"
}

run_cmd() {
    local id="$1"
    shift
    local raw="$ROOT/results/tools/${id}.log"
    local rendered
    rendered="$(printf '%q ' "$@")"
    printf 'COMMAND id=%s argv=%s\n' "$id" "$rendered" | tee "$raw" | tee -a "$MAIN_LOG"
    "$@" >> "$raw" 2>&1
    local rc=$?
    printf 'RAW id=%s exit=%d\n' "$id" "$rc" | tee -a "$raw" | tee -a "$MAIN_LOG"
    case "$id" in
        vvp_*|verilator_run_*)
            grep -v -E '^(COMMAND|RAW)' "$raw" | tee -a "$MAIN_LOG"
            ;;
        yosys_*)
            if [ "$rc" -ne 0 ]; then
                grep -v -E '^(COMMAND|RAW)' "$raw" | tee -a "$MAIN_LOG"
            else
                grep -E '^===|^   Number|^     \$|Warning:|ERROR:' "$raw" | tee -a "$MAIN_LOG"
            fi
            ;;
        *)
            if [ "$rc" -ne 0 ]; then
                grep -v -E '^(COMMAND|RAW)' "$raw" | tee -a "$MAIN_LOG"
            fi
            ;;
    esac
    return 0
}

run_cmd version_iverilog iverilog -V
run_cmd version_yosys yosys -V
run_cmd version_verilator verilator --version
note "TOOL iverilog version=$(iverilog -V 2>&1 | grep -m1 'Icarus Verilog version')"
note "TOOL yosys version=$(yosys -V)"
note "TOOL verilator version=$(verilator --version)"

for spec in fixed_unpacked:fixed_unpacked_array packed:packed_array dynamic:dynamic_array; do
    name="${spec%%:*}"
    top="${spec##*:}"

    run_cmd "iverilog_${name}" iverilog -g2012 -s tb_arrays \
        "-DDUT_MODULE=${top}" "-DARRAY_NAME=\"${name}\"" \
        -o "build/iverilog_${name}.vvp" "src/${top}.sv" src/tb_arrays.sv
    run_cmd "vvp_${name}" vvp "build/iverilog_${name}.vvp"

    run_cmd "verilator_${name}" verilator --cc --exe --build \
        -Wno-fatal -Wno-TIMESCALEMOD --Mdir "build/verilator_${name}" \
        --top-module "$top" "src/${top}.sv" "src/tb_verilator_${name}.cpp"
    run_cmd "verilator_run_${name}" "build/verilator_${name}/V${top}"

    run_cmd "yosys_${name}" yosys -s "scripts/synth_${name}.ys"
done

run_cmd iverilog_fault iverilog -g2012 -s tb_arrays \
    -DDUT_MODULE=fixed_unpacked_array '-DARRAY_NAME="fixed_unpacked"' \
    -DMUTATE_READ -DEXPECT_FAULT -o build/iverilog_fault.vvp \
    src/fixed_unpacked_array.sv src/tb_arrays.sv
run_cmd vvp_fault vvp build/iverilog_fault.vvp

run_cmd iverilog_recovery iverilog -g2012 -s tb_arrays \
    -DDUT_MODULE=fixed_unpacked_array '-DARRAY_NAME="fixed_unpacked"' \
    -o build/iverilog_recovery.vvp src/fixed_unpacked_array.sv src/tb_arrays.sv
run_cmd vvp_recovery vvp build/iverilog_recovery.vvp

node scripts/check-results.mjs "$MAIN_LOG" "$ROOT" --write-matrix "$ROOT/results/matrix.tsv"
base_rc=$?
node scripts/check-results.mjs "$MAIN_LOG" "$ROOT" --self-test
negative_rc=$?

if [ "$base_rc" -eq 0 ] && [ "$negative_rc" -eq 0 ]; then
    note "RESULT regression PASS"
    exit 0
fi
note "RESULT regression FAIL baseline_exit=${base_rc} negative_exit=${negative_rc}"
exit 1
