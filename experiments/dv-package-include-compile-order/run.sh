#!/usr/bin/env bash
set -uo pipefail

cd "$(dirname "$0")"
BUILD_DIR=".build"
rm -rf "$BUILD_DIR"
mkdir -p "$BUILD_DIR"

fail() {
    echo "RUN_FAIL: $1"
    exit 1
}

expect_text() {
    local file="$1"
    local text="$2"
    grep -F "$text" "$file" >/dev/null || fail "missing diagnostic: $text"
}

reject_text() {
    local file="$1"
    local text="$2"
    if grep -F "$text" "$file" >/dev/null; then
        fail "unexpected diagnostic in isolated order probe: $text"
    fi
}

echo "Icarus package/include compile-order experiment"
iverilog -V | sed -n '1p'
verilator --version

echo
echo "=== 1A. Icarus only consumer-first: tb -> common_pkg -> types_pkg ==="
CMD="iverilog -g2012 -s tb_shared_contract -o $BUILD_DIR/order_consumer_first.vvp tb/tb_shared_contract.sv rtl/common_pkg.sv rtl/types_pkg.sv"
echo "$ $CMD"
set +e
iverilog -g2012 -s tb_shared_contract -o "$BUILD_DIR/order_consumer_first.vvp" \
    tb/tb_shared_contract.sv rtl/common_pkg.sv rtl/types_pkg.sv \
    >"$BUILD_DIR/order_consumer_first.log" 2>&1
order_consumer_rc=$?
set -e
cat "$BUILD_DIR/order_consumer_first.log"
echo "order_consumer_first compile_exit=$order_consumer_rc"
[[ $order_consumer_rc -eq 8 ]] || fail "consumer-first probe returned unexpected exit=$order_consumer_rc"
expect_text "$BUILD_DIR/order_consumer_first.log" "tb/tb_shared_contract.sv:2: syntax error"
reject_text "$BUILD_DIR/order_consumer_first.log" "rtl/types_pkg.sv:2: syntax error"

echo
echo "=== 1B. Icarus only package-dependency inversion: types_pkg -> common_pkg -> tb ==="
CMD="iverilog -g2012 -s tb_shared_contract -o $BUILD_DIR/order_dependency_wrong.vvp rtl/types_pkg.sv rtl/common_pkg.sv tb/tb_shared_contract.sv"
echo "$ $CMD"
set +e
iverilog -g2012 -s tb_shared_contract -o "$BUILD_DIR/order_dependency_wrong.vvp" \
    rtl/types_pkg.sv rtl/common_pkg.sv tb/tb_shared_contract.sv \
    >"$BUILD_DIR/order_dependency_wrong.log" 2>&1
order_dependency_rc=$?
set -e
cat "$BUILD_DIR/order_dependency_wrong.log"
echo "order_dependency_wrong compile_exit=$order_dependency_rc"
[[ $order_dependency_rc -eq 2 ]] || fail "dependency-inversion probe returned unexpected exit=$order_dependency_rc"
expect_text "$BUILD_DIR/order_dependency_wrong.log" "rtl/types_pkg.sv:2: syntax error"
reject_text "$BUILD_DIR/order_dependency_wrong.log" "tb/tb_shared_contract.sv:"

echo
echo "=== 1C. Verilator only consumer-first: tb -> common_pkg -> types_pkg ==="
CMD="verilator --lint-only --timing --top-module tb_shared_contract tb/tb_shared_contract.sv rtl/common_pkg.sv rtl/types_pkg.sv"
echo "$ $CMD"
set +e
verilator --lint-only --timing --top-module tb_shared_contract \
    tb/tb_shared_contract.sv rtl/common_pkg.sv rtl/types_pkg.sv \
    >"$BUILD_DIR/verilator_consumer_first.log" 2>&1
verilator_consumer_rc=$?
set -e
cat "$BUILD_DIR/verilator_consumer_first.log"
echo "verilator_consumer_first lint_exit=$verilator_consumer_rc"
[[ $verilator_consumer_rc -eq 1 ]] || fail "Verilator consumer-first probe returned unexpected exit=$verilator_consumer_rc"
expect_text "$BUILD_DIR/verilator_consumer_first.log" "Reference to 'packet_t' before declaration"
expect_text "$BUILD_DIR/verilator_consumer_first.log" "Exiting due to 4 error(s)"
reject_text "$BUILD_DIR/verilator_consumer_first.log" "Reference to 'data_word_t' before declaration"

echo
echo "=== 1D. Verilator only package-dependency inversion: types_pkg -> common_pkg -> tb ==="
CMD="verilator --lint-only --timing --top-module tb_shared_contract rtl/types_pkg.sv rtl/common_pkg.sv tb/tb_shared_contract.sv"
echo "$ $CMD"
set +e
verilator --lint-only --timing --top-module tb_shared_contract \
    rtl/types_pkg.sv rtl/common_pkg.sv tb/tb_shared_contract.sv \
    >"$BUILD_DIR/verilator_dependency_wrong.log" 2>&1
verilator_dependency_rc=$?
set -e
cat "$BUILD_DIR/verilator_dependency_wrong.log"
echo "verilator_dependency_wrong lint_exit=$verilator_dependency_rc"
[[ $verilator_dependency_rc -eq 1 ]] || fail "Verilator dependency-inversion probe returned unexpected exit=$verilator_dependency_rc"
expect_text "$BUILD_DIR/verilator_dependency_wrong.log" "Reference to 'data_word_t' before declaration"
expect_text "$BUILD_DIR/verilator_dependency_wrong.log" "Exiting due to 1 error(s)"
reject_text "$BUILD_DIR/verilator_dependency_wrong.log" "Reference to 'packet_t' before declaration"

echo
echo "=== 1E. Verilator correct order: common_pkg -> types_pkg -> tb ==="
CMD="verilator --lint-only --timing --top-module tb_shared_contract rtl/common_pkg.sv rtl/types_pkg.sv tb/tb_shared_contract.sv"
echo "$ $CMD"
verilator --lint-only --timing --top-module tb_shared_contract \
    rtl/common_pkg.sv rtl/types_pkg.sv tb/tb_shared_contract.sv \
    >"$BUILD_DIR/verilator_shared_pass.log" 2>&1
verilator_shared_rc=$?
cat "$BUILD_DIR/verilator_shared_pass.log"
echo "verilator_shared_contract lint_exit=$verilator_shared_rc"
[[ $verilator_shared_rc -eq 0 ]] || fail "Verilator rejected correct shared-contract order"

echo
echo "=== 2A. Unguarded module: same header included twice ==="
CMD="iverilog -g2012 -Iinclude -o $BUILD_DIR/include_broken.vvp tb/tb_include_twice.sv"
echo "$ $CMD"
set +e
iverilog -g2012 -Iinclude -o "$BUILD_DIR/include_broken.vvp" \
    tb/tb_include_twice.sv >"$BUILD_DIR/include_broken.log" 2>&1
include_broken_rc=$?
set -e
cat "$BUILD_DIR/include_broken.log"
echo "include_broken compile_exit=$include_broken_rc"
[[ $include_broken_rc -ne 0 ]] || fail "duplicate unguarded typedefs unexpectedly compiled"
expect_text "$BUILD_DIR/include_broken.log" 'Type identifier `legacy_byte_t` has already been declared in this scope'
expect_text "$BUILD_DIR/include_broken.log" 'Type identifier `legacy_packet_t` has already been declared in this scope'

echo
echo "=== 2B. Guarded counterpart module: same two includes ==="
CMD="iverilog -g2012 -Iinclude -o $BUILD_DIR/include_fixed.vvp tb/tb_include_guarded.sv"
echo "$ $CMD"
iverilog -g2012 -Iinclude -o "$BUILD_DIR/include_fixed.vvp" \
    tb/tb_include_guarded.sv >"$BUILD_DIR/include_fixed_compile.log" 2>&1 || {
    cat "$BUILD_DIR/include_fixed_compile.log"
    fail "guarded include did not compile"
}
cat "$BUILD_DIR/include_fixed_compile.log"
echo "$ vvp $BUILD_DIR/include_fixed.vvp"
vvp "$BUILD_DIR/include_fixed.vvp" | tee "$BUILD_DIR/include_fixed_run.log"
include_fixed_rc=${PIPESTATUS[0]}
echo "include_fixed sim_exit=$include_fixed_rc"
[[ $include_fixed_rc -eq 0 ]] || fail "guarded include smoke test failed"
expect_text "$BUILD_DIR/include_fixed_run.log" "GUARDED_INCLUDE_PASS data=5a len=3"

echo
echo "=== 3A. Package regression: shared contract TB ==="
SHARED_SOURCES="rtl/common_pkg.sv rtl/types_pkg.sv rtl/packet_unpacker.sv tb/tb_shared_contract.sv"
CMD="iverilog -g2012 -s tb_shared_contract -o $BUILD_DIR/shared_contract.vvp $SHARED_SOURCES"
echo "$ $CMD"
iverilog -g2012 -s tb_shared_contract -o "$BUILD_DIR/shared_contract.vvp" \
    $SHARED_SOURCES >"$BUILD_DIR/shared_compile.log" 2>&1 || {
    cat "$BUILD_DIR/shared_compile.log"
    fail "shared package regression did not compile"
}
cat "$BUILD_DIR/shared_compile.log"
echo "$ vvp $BUILD_DIR/shared_contract.vvp"
vvp "$BUILD_DIR/shared_contract.vvp" | tee "$BUILD_DIR/shared_run.log"
shared_rc=${PIPESTATUS[0]}
echo "shared_contract sim_exit=$shared_rc"
[[ $shared_rc -eq 0 ]] || fail "shared contract regression failed"
expect_text "$BUILD_DIR/shared_run.log" "SHARED_CONTRACT_PASS data_width=8 packet_bits=12 max_len=12 packed=f04"

echo
echo "=== 3B. Package regression: DUT and packet TB use the same 12-bit type ==="
PACKET_SOURCES="rtl/common_pkg.sv rtl/types_pkg.sv rtl/packet_unpacker.sv tb/tb_packet_unpacker.sv"
CMD="iverilog -g2012 -s tb_packet_unpacker -o $BUILD_DIR/packet_regression.vvp $PACKET_SOURCES"
echo "$ $CMD"
iverilog -g2012 -s tb_packet_unpacker -o "$BUILD_DIR/packet_regression.vvp" \
    $PACKET_SOURCES >"$BUILD_DIR/packet_compile.log" 2>&1 || {
    cat "$BUILD_DIR/packet_compile.log"
    fail "packet regression did not compile"
}
cat "$BUILD_DIR/packet_compile.log"
echo "$ vvp $BUILD_DIR/packet_regression.vvp"
vvp "$BUILD_DIR/packet_regression.vvp" | tee "$BUILD_DIR/packet_run.log"
packet_rc=${PIPESTATUS[0]}
echo "packet_regression sim_exit=$packet_rc"
[[ $packet_rc -eq 0 ]] || fail "packet unpacker regression failed"
expect_text "$BUILD_DIR/packet_run.log" "PACKET_REGRESSION_PASS checks=6 data_width=8 max_len=12"

echo
echo "=== 3C. Copied 5-bit len: compile warning, truncation, and expected test failure ==="
COPY_SOURCES="rtl/common_pkg.sv rtl/types_pkg.sv rtl/packet_unpacker.sv tb/tb_copied_typedef.sv"
CMD="iverilog -g2012 -s tb_copied_typedef -o $BUILD_DIR/copied_typedef.vvp $COPY_SOURCES"
echo "$ $CMD"
iverilog -g2012 -s tb_copied_typedef -o "$BUILD_DIR/copied_typedef.vvp" \
    $COPY_SOURCES >"$BUILD_DIR/copied_compile.log" 2>&1
copy_compile_rc=$?
cat "$BUILD_DIR/copied_compile.log"
echo "copied_typedef compile_exit=$copy_compile_rc"
[[ $copy_compile_rc -eq 0 ]] || fail "copied-type drift probe did not compile as intended"
expect_text "$BUILD_DIR/copied_compile.log" "expects 12 bit(s), given 13"
echo "$ vvp $BUILD_DIR/copied_typedef.vvp"
set +e
vvp "$BUILD_DIR/copied_typedef.vvp" >"$BUILD_DIR/copied_run.log" 2>&1
copy_run_rc=$?
set -e
cat "$BUILD_DIR/copied_run.log"
echo "copied_typedef sim_exit=$copy_run_rc"
[[ $copy_run_rc -ne 0 ]] || fail "copied typedef drift escaped the checker"
expect_text "$BUILD_DIR/copied_run.log" "COPY_DRIFT_OBSERVE source_len=16 dut_len=0 length_ok=1"
expect_text "$BUILD_DIR/copied_run.log" "copied typedef drifted: 5'd16 was truncated and accepted"

echo
echo "PASS: isolated consumer-first and dependency-inversion probes rejected;"
echo "PASS: guarded include accepted; two package consumers regressed;"
echo "PASS: copied typedef drift produced a real width warning and a nonzero simulation exit."
echo "run_exit=0"
