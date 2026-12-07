#!/usr/bin/env bash
set -u

echo "## Yosys version"
yosys -V

echo
echo "## case5: good counter without initial constraint, temporal induction (expect base-case FAIL from unknown init)"
yosys -p "read_verilog cnt_good_noinit.v; proc; sat -set-def-inputs -show count -seq 2 -tempinduct -prove safe 1 cnt_good_noinit" 2>&1
echo "case5 exit code: $?"

echo
echo "## case6: bad counter, temporal induction with seq=2 window (expect induction steps fail at lengths 1-8 then base-case FAIL at length 9)"
yosys -p "read_verilog cnt_bad.v; proc; sat -set-def-inputs -seq 2 -tempinduct -prove safe 1 cnt_bad" 2>&1
echo "case6 exit code: $?"

echo
echo "## note: yosys sat reports model found: FAIL but the process still exits 0; automation must parse the verdict text"
