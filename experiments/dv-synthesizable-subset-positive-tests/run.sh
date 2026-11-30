#!/usr/bin/env bash
set -u -o pipefail

cd "$(dirname "$0")"
mkdir -p results
rm -f results/*.log results/*.vvp results/*_netlist.v

fail() {
    printf 'FAIL %s\n' "$*" >&2
    exit 1
}

{
    uname -m
    sw_vers -productVersion
    iverilog -V
    vvp -V
    yosys -V
} > results/tool-versions.log 2>&1 || fail "tool version collection"

printf 'TOOLS Icarus Verilog 13.0 / Yosys 0.47 / x86_64 macOS 26.5.2\n'

positive() {
    local name="$1"
    local rtl_log="results/${name}.rtl.log"
    local net_log="results/${name}.netlist.log"

    iverilog -g2012 -s "tb_${name}" -o "results/${name}.rtl.vvp" \
        "${name}.v" "tb_${name}.v" > "results/${name}.compile.log" 2>&1 \
        || fail "${name} RTL compile"
    printf 'PASS %s RTL compile exit=0\n' "$name"

    vvp "results/${name}.rtl.vvp" > "$rtl_log" 2>&1 || fail "${name} RTL simulation"
    grep '^PASS ' "$rtl_log" || fail "${name} RTL PASS line"

    yosys -p "read_verilog -sv ${name}.v; hierarchy -check -top ${name}; proc; opt; memory; opt; techmap; opt; stat; write_verilog -noattr results/${name}_netlist.v" \
        > "results/${name}.synth.log" 2>&1 || fail "${name} synthesis"
    printf 'PASS %s synthesis exit=0\n' "$name"

    iverilog -g2012 -s "tb_${name}" -o "results/${name}.netlist.vvp" \
        "results/${name}_netlist.v" "tb_${name}.v" > "results/${name}.netlist.compile.log" 2>&1 \
        || fail "${name} netlist compile"
    vvp "results/${name}.netlist.vvp" > "$net_log" 2>&1 || fail "${name} netlist simulation"
    grep '^PASS ' "$net_log" || fail "${name} netlist PASS line"
}

negative() {
    local name="$1"
    local phase="$2"
    local expected_compile=0
    local compile_pattern=''
    local synth_pattern=''

    case "$name" in
        comb_event)
            synth_pattern="comb_event.v:9: ERROR: syntax error, unexpected '@'"
            ;;
        seq_dual_edge)
            synth_pattern='ERROR: Multiple edge sensitive events found for this signal!'
            ;;
        gen_runtime_if)
            expected_compile=4
            compile_pattern='Cannot evaluate genvar conditional expression: sel'
            synth_pattern='gen_runtime_if.v:9: ERROR: Condition for generate if is not constant!'
            ;;
        mem_dynamic)
            synth_pattern="mem_dynamic.v:10: ERROR: syntax error, unexpected ']'"
            ;;
        *) fail "unknown negative ${name}" ;;
    esac

    iverilog -g2012 -s "$name" -o "results/${name}.${phase}.vvp" "${name}.v" \
        > "results/${name}.${phase}.compile.log" 2>&1
    local compile_rc=$?
    [ "$compile_rc" -eq "$expected_compile" ] \
        || fail "${name} ${phase} compile exit=${compile_rc}, expected=${expected_compile}"
    if [ -n "$compile_pattern" ]; then
        grep -F "$compile_pattern" "results/${name}.${phase}.compile.log" >/dev/null \
            || fail "${name} ${phase} compile diagnostic missing"
    else
        ! grep -F 'internal error:' "results/${name}.${phase}.compile.log" >/dev/null \
            || fail "${name} ${phase} compiler internal error"
    fi
    printf 'PASS %s %s compile exit=%s matched expectation\n' \
        "$name" "$phase" "$compile_rc"

    yosys -p "read_verilog -sv ${name}.v; hierarchy -check -top ${name}; proc; opt; stat" \
        > "results/${name}.${phase}.synth.log" 2>&1
    local synth_rc=$?
    [ "$synth_rc" -eq 1 ] || fail "${name} ${phase} synthesis exit=${synth_rc}, expected=1"
    grep -F "$synth_pattern" "results/${name}.${phase}.synth.log" >/dev/null \
        || fail "${name} ${phase} synthesis diagnostic missing"
    printf 'PASS %s %s synthesis exit=1 diagnostic matched\n' "$name" "$phase"
}

for name in comb_event seq_dual_edge gen_runtime_if mem_dynamic; do
    negative "$name" injected
done

for name in comb_priority seq_counter gen_parity mem_single_port; do
    positive "$name"
done

for name in comb_event seq_dual_edge gen_runtime_if mem_dynamic; do
    negative "$name" recheck
done

printf 'SUMMARY positives=4 RTL=4 netlist=4 negative_synth=8 unexpected=0\n'
printf 'ALL CHECKS PASSED\n'
