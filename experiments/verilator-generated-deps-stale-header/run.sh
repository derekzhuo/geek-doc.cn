#!/usr/bin/env bash
# Reproduces every scenario in the tutorial from a clean state.
# Logs to run1.log; RTL files are restored on exit so the tree stays clean.
set -u
cd "$(dirname "$0")"
LOG=run1.log
: > "$LOG"

step() { printf '\n===== %s =====\n' "$1" | tee -a "$LOG"; }
run() {
    printf '+ %s\n' "$*" | tee -a "$LOG"
    "$@" >>"$LOG" 2>&1
}

restore() {
    cat > rtl/params.svh <<'EOF'
// Included parameter header. The whole lab hinges on whether the build system
// notices edits to a file reached only through `include.
localparam int EXTRA_BIAS = 0;
EOF
}
trap restore EXIT
restore

verilator --version
cmake --version | head -1
ninja --version

# --- Scenario 1: clean build with --MMD depfile -----------------------------
step "S1 clean build with depfile (build-dep)"
rm -rf build-dep
run cmake -S . -B build-dep -G Ninja -DUSE_DEPFILE=ON
run cmake --build build-dep
run ./build-dep/sim

step "S1 depfile content (note rtl/params.svh is tracked)"
cat build-dep/verilated/Vdut/Vdut__ver.d | tee -a "$LOG"

# --- Scenario 2: edit included header, depfile makes generation re-run ------
step "S2 edit params.svh BIAS 0 -> 100, ninja -d explain"
restore
sed -i '' 's/EXTRA_BIAS = 0/EXTRA_BIAS = 100/' rtl/params.svh
cat rtl/params.svh | tee -a "$LOG"
run cmake --build build-dep -- -d explain
run ./build-dep/sim
restore

# --- Scenario 3: same edit without DEPFILE -> stale generated model ---------
step "S3 clean build WITHOUT depfile (build-nodep)"
rm -rf build-nodep
run cmake -S . -B build-nodep -G Ninja -DUSE_DEPFILE=OFF
run cmake --build build-nodep
run ./build-nodep/sim

step "S3 edit params.svh BIAS 0 -> 200, ninja sees no work (STALE)"
sed -i '' 's/EXTRA_BIAS = 0/EXTRA_BIAS = 200/' rtl/params.svh
cat rtl/params.svh | tee -a "$LOG"
run cmake --build build-nodep -- -d explain
run ./build-nodep/sim
step "S3 stale proof: sim still prints old values; force regeneration via stamp"
run rm build-nodep/verilated/Vdut/generate.stamp
run cmake --build build-nodep
run ./build-nodep/sim
restore

# --- Scenario 4: generated files are outputs, never hand-edit them ----------
step "S4a delete Vdut__Dpi.h: BYPRODUCTS makes Ninja regenerate it (rc=0)"
run cmake --build build-dep
run rm build-dep/verilated/Vdut/Vdut__Dpi.h
cmake --build build-dep >>"$LOG" 2>&1
printf 'build rc after header delete = %d (BYPRODUCTS self-heals)\n' "$?" | tee -a "$LOG"
run ./build-dep/sim

step "S4b hand-edit generated header, then touch RTL: edit is overwritten"
HDR=build-dep/verilated/Vdut/Vdut__Dpi.h
grep -c "HAND_EDIT_MARKER" "$HDR" | tee -a "$LOG" || true
printf '// HAND_EDIT_MARKER do not keep me\n' >> "$HDR"
grep -c "HAND_EDIT_MARKER" "$HDR" | tee -a "$LOG"
run touch rtl/dut.sv
run cmake --build build-dep
printf 'marker count after regeneration (expect 0): ' | tee -a "$LOG"
grep -c "HAND_EDIT_MARKER" "$HDR" | tee -a "$LOG" || true
run ./build-dep/sim

# --- Scenario 5: RTL syntax error fails at generation, no broken binary -----
step "S5 inject syntax error into dut.sv"
cp rtl/dut.sv /tmp/dut.sv.bak
printf 'this_is_not_legal_systemverilog;\n' >> rtl/dut.sv
cmake --build build-dep >>"$LOG" 2>&1
printf 'build rc with syntax error = %d (expected nonzero)\n' "$?" | tee -a "$LOG"
cp /tmp/dut.sv.bak rtl/dut.sv
run cmake --build build-dep
run ./build-dep/sim

step "ALL SCENARIOS COMPLETE"
