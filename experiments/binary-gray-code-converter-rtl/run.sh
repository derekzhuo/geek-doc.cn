#!/usr/bin/env bash
set -euo pipefail

ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
cd "$ROOT"

mkdir -p build results
: > results/run.log
exec > >(tee -a results/run.log) 2>&1

cleanup() {
    local status=$?
    if [[ $status -eq 0 ]]; then
        rm -rf build
    fi
}
trap cleanup EXIT

echo '$ bash run.sh'
echo "== Environment =="
{
    echo "date=$(date +%F)"
    echo "system=$(uname -s) $(uname -r) $(uname -m)"
    sw_vers -productVersion 2>/dev/null | sed 's/^/macos=/' || true
    yosys -V
    iverilog -V 2>&1 | sed -n '1p'
    python3 --version
} | tee results/environment.txt

echo
echo "== Generate independent expected vectors =="
python3 scripts/gen_vectors.py

echo
echo "== Exhaustive simulation WIDTH=1..8 and supplemental WIDTH=16 =="
for width in 1 2 3 4 5 6 7 8 16; do
    if [[ $width -le 8 ]]; then
        count=$((1 << width))
    else
        count=64
    fi
    sim="build/sim_w${width}"
    iverilog -g2012 -Wall -s exhaustive_tb \
        -Pexhaustive_tb.WIDTH="${width}" \
        -Pexhaustive_tb.VECTOR_COUNT="${count}" \
        -o "$sim" \
        rtl/bin2gray.sv rtl/gray2bin.sv tb/exhaustive_tb.sv
    vvp "$sim" "+VECTORS=vectors/w${width}.memh" | tee "results/sim_w${width}.log"
    grep -q "PASS WIDTH=${width} vectors=${count} checks=$((3 * count)) .*errors=0" \
        "results/sim_w${width}.log"
done

echo
echo "== WIDTH=0 parameter rejection in both directions =="
for direction in b2g g2b; do
    if [[ $direction == b2g ]]; then
        top=bin2gray
        decoder=0
    else
        top=gray2bin
        decoder=1
    fi
    zero_log="results/width-zero-${direction}.log"
    set +e
    iverilog -g2012 -s width_zero_tb -Pwidth_zero_tb.DECODER="${decoder}" \
        -o "build/sim_w0_${direction}" \
        "rtl/${top}.sv" tb/width_zero_tb.sv \
        > "$zero_log" 2>&1
    status=$?
    if [[ $status -eq 0 ]]; then
        vvp "build/sim_w0_${direction}" >> "$zero_log" 2>&1
        status=$?
    fi
    set -e
    cat "$zero_log"
    if [[ $status -eq 0 ]]; then
        echo "ERROR: WIDTH=0 was accepted by ${top}"
        exit 1
    fi
    grep -q "${top}: WIDTH must be at least 1, got 0" "$zero_log"
    echo "WIDTH_ZERO ${top} rejected as expected; nonzero status=${status}"
done

echo
echo "== Negative control: inverted decoder top bit at WIDTH=4 =="
python3 scripts/make_negative.py rtl/gray2bin.sv build/gray2bin_bad.sv
set +e
iverilog -g2012 -Wall -s exhaustive_tb \
    -Pexhaustive_tb.WIDTH=4 \
    -Pexhaustive_tb.VECTOR_COUNT=16 \
    -o build/sim_negative \
    rtl/bin2gray.sv build/gray2bin_bad.sv tb/exhaustive_tb.sv \
    > build/negative-compile.log 2>&1
status=$?
if [[ $status -eq 0 ]]; then
    vvp build/sim_negative +VECTORS=vectors/w4.memh \
        > results/negative-control.log 2>&1
    status=$?
else
    cat build/negative-compile.log > results/negative-control.log
fi
set -e
if [[ $status -eq 0 ]]; then
    echo "ERROR: faulty gray2bin survived the exhaustive test"
    exit 1
fi
grep -q "G2B mismatch width=4" results/negative-control.log
grep -q "FAIL WIDTH=4 vectors=16" results/negative-control.log
{
    echo '$ python3 scripts/make_negative.py rtl/gray2bin.sv build/gray2bin_bad.sv'
    echo '$ iverilog -g2012 -s exhaustive_tb -Pexhaustive_tb.WIDTH=4 -Pexhaustive_tb.VECTOR_COUNT=16 ...'
    echo '$ vvp build/sim_negative +VECTORS=vectors/w4.memh'
    cat results/negative-control.log
    echo "NEGATIVE_CONTROL rejected as expected; nonzero status=${status}"
} > results/negative-control.tmp
mv results/negative-control.tmp results/negative-control.log
grep -E "G2B mismatch|FAIL WIDTH|NEGATIVE_CONTROL" results/negative-control.log | sed -n '1,5p'

echo
echo "== Synthesized SAT equivalence WIDTH=1,2,4,8 =="
for width in 1 2 4 8; do
    for direction in b2g g2b; do
        if [[ $direction == b2g ]]; then
            top=bin2gray
        else
            top=gray2bin
        fi
        synth_log="results/synth_${direction}_w${width}.log"
        yosys -p "read_verilog -sv rtl/${top}.sv; chparam -set WIDTH ${width} ${top}; synth -top ${top}; check; write_verilog -noattr build/${top}_w${width}_gate.v" \
            > "$synth_log" 2>&1
    done

    formal_log="results/formal_w${width}.log"
    yosys -p "read_verilog -sv tb/formal_reference.sv; read_verilog -sv tb/formal_miter.sv; read_verilog build/bin2gray_w${width}_gate.v build/gray2bin_w${width}_gate.v; chparam -set WIDTH ${width} formal_miter; hierarchy -top formal_miter; proc; opt; flatten; opt; sat -verify -prove mismatch 0" \
        > "$formal_log" 2>&1
    if ! grep -Eq "SAT proof successful|Proof successful|SAT proof finished - no model found: SUCCESS!" "$formal_log"; then
        echo "ERROR: no successful SAT proof marker in $formal_log"
        tail -n 40 "$formal_log"
        exit 1
    fi
    grep -E "SAT proof successful|Proof successful|SAT proof finished - no model found: SUCCESS!" "$formal_log" | sed -n '1p'
    echo "FORMAL_PASS WIDTH=${width} bin2gray+gray2bin synthesized gates vs independent references"
done

{
    echo "exhaustive_widths=1,2,3,4,5,6,7,8"
    echo "exhaustive_vectors=510"
    echo "supplementary_width=16"
    echo "supplementary_vectors=64"
    echo "direction_checks=1148"
    echo "roundtrip_checks=574"
    echo "total_simulation_checks=1722"
    echo "formal_widths=1,2,4,8"
    echo "formal_directions=bin2gray,gray2bin"
    echo "negative_control=rejected_with_G2B_mismatch"
    echo "width_zero=rejected_with_explicit_parameter_error"
} | tee results/summary.txt

echo
echo "ALL_CHECKS_PASSED"
