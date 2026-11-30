#!/usr/bin/env bash
set -uo pipefail

cd "$(dirname "$0")"
BUILD_DIR=".build"
rm -rf "$BUILD_DIR"
mkdir -p "$BUILD_DIR"
trap 'rm -rf "$BUILD_DIR"' EXIT

run_sim() {
    local name="$1"
    shift
    echo "=== SIM $name ==="
    echo "$ iverilog -g2012 $* -s tb_packet_layout -o $BUILD_DIR/$name.vvp packet_pkg.sv tb_packet_layout.sv"
    iverilog -g2012 "$@" -s tb_packet_layout -o "$BUILD_DIR/$name.vvp" packet_pkg.sv tb_packet_layout.sv
    local compile_rc=$?
    echo "$name compile_exit=$compile_rc"
    if [[ $compile_rc -ne 0 ]]; then
        return "$compile_rc"
    fi
    echo "$ vvp $BUILD_DIR/$name.vvp"
    vvp "$BUILD_DIR/$name.vvp" 2>&1 | tee "$BUILD_DIR/$name.log"
    local sim_rc=${PIPESTATUS[0]}
    echo "$name sim_exit=$sim_rc"
    return "$sim_rc"
}

negative_control() {
    echo "=== NEGATIVE CONTROL: demand success from the swapped layout ==="
    set +e
    run_sim negative_control -DSWAP_VALID_SEQUENCE
    local rc=$?
    set -e
    if [[ $rc -eq 0 ]]; then
        echo "NEGATIVE_CONTROL_FAIL checker accepted the swapped layout"
        return 1
    fi
    echo "NEGATIVE_CONTROL_FAIL expected success, observed intentional failure exit=$rc"
    return 1
}

if [[ "${1:-}" == "--negative-control" ]]; then
    negative_control
    exit $?
elif [[ $# -ne 0 ]]; then
    echo "usage: bash run.sh [--negative-control]"
    exit 2
fi

iverilog -V | sed -n '1p'
verilator --version

run_sim protocol_fixed
fixed_rc=$?
if [[ $fixed_rc -ne 0 ]]; then
    echo "RUN_FAIL fixed protocol layout did not pass"
    exit "$fixed_rc"
fi

set +e
run_sim swapped_fields -DSWAP_VALID_SEQUENCE
swapped_rc=$?
set -e
if [[ $swapped_rc -eq 0 ]]; then
    echo "RUN_FAIL swapped declaration order escaped the checker"
    exit 1
fi
if [[ $swapped_rc -ne 1 ]]; then
    echo "RUN_FAIL swapped layout returned unexpected exit=$swapped_rc instead of 1"
    exit 1
fi
swapped_log="$BUILD_DIR/swapped_fields.log"
required_diagnostics=(
    'LAYOUT_FAIL field=serialized expected=0xa5daaabc actual=0xa5d55abc'
    'WIDTH_PASS total=32'
    'LAYOUT_FAIL field=valid expected=0x1 actual=0x0 width=1'
    'LAYOUT_FAIL field=seq expected=0x2a actual=0x55 width=7'
    'LAYOUT_RESULT FAIL mismatches=3'
)
for diagnostic in "${required_diagnostics[@]}"; do
    if ! grep -F "$diagnostic" "$swapped_log" >/dev/null; then
        echo "RUN_FAIL swapped layout missing exact diagnostic: $diagnostic"
        exit 1
    fi
done

echo "=== LINT deliberate 32-to-31-bit assignment ==="
echo "$ verilator --lint-only -Wall --top-module lint_width packet_pkg.sv lint_width.sv"
set +e
verilator --lint-only -Wall --top-module lint_width packet_pkg.sv lint_width.sv >"$BUILD_DIR/lint.log" 2>&1
lint_rc=$?
set -e
cat "$BUILD_DIR/lint.log"
echo "lint_width exit=$lint_rc"
if [[ $lint_rc -ne 1 ]]; then
    echo "RUN_FAIL width lint returned unexpected exit=$lint_rc instead of 1"
    exit 1
fi
if ! grep -F "%Warning-WIDTHTRUNC:" "$BUILD_DIR/lint.log" >/dev/null || \
   ! grep -F "expects 31 bits" "$BUILD_DIR/lint.log" >/dev/null || \
   ! grep -F "generates 32 bits" "$BUILD_DIR/lint.log" >/dev/null; then
    echo "RUN_FAIL width lint lacked the specified WIDTHTRUNC 32-to-31 diagnostic"
    exit 1
fi

echo "=== RECOVERY: original declaration order, same protocol vector ==="
run_sim recovered
recovered_rc=$?
if [[ $recovered_rc -ne 0 ]]; then
    echo "RUN_FAIL recovery did not restore the original passing behavior"
    exit "$recovered_rc"
fi

echo "PASS: independent 32-bit expectation, five field offsets, exact swapped-layout failure, and recovery verified."
echo "PASS: Verilator WIDTHTRUNC check is separate evidence; it does not validate packed-field ordering."
echo "run_exit=0"
