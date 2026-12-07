#!/usr/bin/env bash
set -u

echo "## Yosys version"
yosys -V

echo
echo "## case1: good counter, BMC bounded proof, seq=12"
yosys -p "read_verilog cnt_good.v; proc; sat -set-def-inputs -seq 12 -prove safe 1 cnt_good" 2>&1
echo "case1 exit code: $?"

echo
echo "## case2: bad counter, BMC seq=5 (bad state needs 10 enables, expect shallow false-pass SUCCESS)"
yosys -p "read_verilog cnt_bad.v; proc; sat -set-def-inputs -seq 5 -prove safe 1 cnt_bad" 2>&1
echo "case2 exit code: $?"

echo
echo "## case3: bad counter, BMC seq=12 with -show trace (expect FAIL and count=12 trace)"
yosys -p "read_verilog cnt_bad.v; proc; sat -set-def-inputs -show count -show safe -seq 12 -prove safe 1 cnt_bad" 2>&1
echo "case3 exit code: $?"

echo
echo "## case4: good counter, temporal induction length 1 (expect all-length SUCCESS)"
yosys -p "read_verilog cnt_good.v; proc; sat -set-def-inputs -seq 2 -tempinduct -prove safe 1 cnt_good" 2>&1
echo "case4 exit code: $?"
