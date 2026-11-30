#!/usr/bin/env bash
set -u -o pipefail
cd "$(dirname "$0")"
mkdir -p results
SBY=${SBY:-sby}
overall=0

printf 'TOOL yosys=%s\n' "$(yosys -V)"
printf 'TOOL iverilog=%s\n' "$(iverilog -V 2>&1 | perl -ne 'print $1 if /^Icarus Verilog version ([^ ]+)/')"
printf 'TOOL solver=%s\n' "$(z3 --version)"

run_sim() {
    local name=$1 define=$2 expected_rc=$3 expected_summary=$4
    iverilog -g2012 -s tb_onehot_fsm $define \
        -o "results/${name}.v" rtl/onehot_fsm.sv tb/tb_onehot_fsm.sv
    local compile_rc=$?
    set +e
    vvp "results/${name}.v" > "results/${name}.log" 2>&1
    local rc=$?
    set -e
    printf 'SIM name=%s compile_exit=%d run_exit=%d\n' "$name" "$compile_rc" "$rc"
    perl -ne 'print if /^(LEGAL|WITNESS|DIAG|SUMMARY|RESULT)/' "results/${name}.log"
    if [ "$compile_rc" -ne 0 ] || [ "$rc" -ne "$expected_rc" ] || \
       ! grep -qF "$expected_summary" "results/${name}.log"; then
        overall=1
    fi
}

set -e
run_sim normal "" 0 "SUMMARY tests=9 passed=9 failed=0"
run_sim faulty "-D FAULTY_DEFAULT" 1 "SUMMARY tests=9 passed=4 failed=5"
if [ "$(grep -c '^DIAG kind=illegal' results/faulty.log)" -ne 5 ]; then
    overall=1
fi
printf 'SIM faulty_diagnostics=5 expected_rejection=confirmed\n'

run_stat() {
    local width=$1
    set +e
    yosys -l "results/elab_w${width}.log" -p \
        "read_verilog -sv rtl/onehot_fsm.sv synth/stat_wrappers.sv; hierarchy -top stat_w${width}; proc; stat -width" \
        >/dev/null 2>&1
    local elab_rc=$?
    yosys -l "results/stat_w${width}.log" -p \
        "read_verilog -sv rtl/onehot_fsm.sv synth/stat_wrappers.sv; synth -top stat_w${width} -flatten; stat" \
        >/dev/null 2>&1
    local rc=$?
    set -e
    printf 'ELAB STATE_W=%d exit=%d\n' "$width" "$elab_rc"
    perl -ne 'print if /\$dff_/; exit if /\$dff_/' "results/elab_w${width}.log"
    printf 'STAT STATE_W=%d exit=%d\n' "$width" "$rc"
    perl -ne 'print if /Number of wires:|Number of wire bits:|Number of cells:|\$_DFF|\$_NOT_|\$_AND_|\$_OR_|\$_MUX_/; exit if /\$_OR_/' "results/stat_w${width}.log"
    if [ "$elab_rc" -ne 0 ] || [ "$rc" -ne 0 ]; then overall=1; fi
}
run_stat 3
run_stat 5

run_sby() {
    local file=$1 task=$2 expected=$3
    local out="results/${task}.log"
    set +e
    "$SBY" -f "$file" "$task" > "$out" 2>&1
    local rc=$?
    set -e
    if [ "$expected" = pass ]; then
        if [ "$rc" -eq 0 ] && grep -q 'DONE (PASS, rc=0)' "$out"; then
            printf 'FORMAL task=%s exit=0 status=PASS\n' "$task"
        else
            printf 'FORMAL task=%s exit=%d status=UNEXPECTED\n' "$task" "$rc"
            overall=1
        fi
    else
        if [ "$rc" -eq 2 ] && grep -q 'DONE (FAIL, rc=2)' "$out" && \
           grep -q 'Assert failed in onehot_formal: a_default_recovery' "$out" && \
           grep -q 'counterexample trace' "$out"; then
            printf 'FORMAL task=%s exit=2 status=EXPECTED_FAIL assertion=a_default_recovery\n' "$task"
        else
            printf 'FORMAL task=%s exit=%d status=WRONG_REJECTION\n' "$task" "$rc"
            overall=1
        fi
    fi
}

run_sby formal/good.sby bmc pass
run_sby formal/good.sby prove pass
run_sby formal/witness.sby good_bmc pass
run_sby formal/witness.sby good_prove pass
run_sby formal/witness.sby faulty_bmc fail
run_sby formal/witness.sby faulty_prove fail
run_sby formal/witness.sby cover pass
if ! grep -q 'reached cover statement onehot_formal.c_multihot_witness' results/cover.log || \
   ! grep -q 'reached cover statement onehot_formal.c_zero_recovers' results/cover.log; then
    overall=1
fi
printf 'COVER multihot_witness=reached zero_recovers=reached\n'

cp formal/witness_faulty_bmc/engine_0/trace.vcd results/faulty_bmc_trace.vcd
cp formal/witness_faulty_bmc/engine_0/trace.yw results/faulty_bmc_trace.yw
cp formal/witness_faulty_prove/engine_0/trace_induct.vcd results/faulty_induction_trace.vcd
cp formal/witness_faulty_prove/engine_0/trace.yw results/faulty_prove_basecase_trace.yw
for trace in formal/witness_cover/engine_0/*.vcd formal/witness_cover/engine_0/*.yw; do
    [ -e "$trace" ] && cp "$trace" "results/cover_$(basename "$trace")"
done
rm -f results/normal.v results/faulty.v

rm -rf formal/good_bmc formal/good_prove
rm -rf formal/witness_good_bmc formal/witness_good_prove
rm -rf formal/witness_faulty_bmc formal/witness_faulty_prove
rm -rf formal/witness_cover
printf 'RUN overall_exit=%d\n' "$overall"
exit "$overall"
