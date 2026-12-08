#!/usr/bin/env bash
# Independent checks for the path-prefix reproducibility experiment.
# Runs the experiment in an isolated temp copy so the committed matrix.tsv
# snapshot is not overwritten, then asserts the stable invariants (match
# booleans and leak counts). Hash prefixes and temp directory names are volatile
# and are deliberately not asserted.
set -euo pipefail

SRC_DIR="$(cd "$(dirname "$0")" && pwd)"
WORK="$(mktemp -d)"
trap 'rm -rf "$WORK"' EXIT
cp -r "$SRC_DIR/." "$WORK/"
cd "$WORK"
bash run.sh >run-stdout.log 2>&1
MATRIX="$WORK/matrix.tsv"

pass=0
fail=0
check() { # description expected actual
    if [ "$2" = "$3" ]; then
        echo "PASS: $1 ($3)"; pass=$((pass + 1))
    else
        echo "FAIL: $1 expected=[$2] actual=[$3]"; fail=$((fail + 1))
    fi
}
ge() { # description min actual
    if [ "$3" -ge "$2" ]; then
        echo "PASS: $1 ($3>=$2)"; pass=$((pass + 1))
    else
        echo "FAIL: $1 expected>=[$2] actual=[$3]"; fail=$((fail + 1))
    fi
}
field() { # round column-name
    awk -F'\t' -v r="$1" -v c="$2" 'NR==1{for(i=1;i<=NF;i++)h[$i]=i} $1==r{print $(h[c])}' "$MATRIX"
}

[ -f "$MATRIX" ] || { echo "FATAL: matrix.tsv missing"; exit 1; }
check "four rounds recorded" "4" "$(($(wc -l <"$MATRIX") - 1))"

# R1 naive absolute: divergent ELF, both leak channels open
check "R1 ELF differs across dirs" "no" "$(field R1 elf_match)"
ge "R1 baked Verilog path leaks (A)" 1 "$(field R1 v_leak_a)"
ge "R1 baked Verilog path leaks (B)" 1 "$(field R1 v_leak_b)"
ge "R1 C++ __FILE__ path leaks (A)" 1 "$(field R1 cpp_leak_a)"
ge "R1 metadata files carry abs path" 1 "$(field R1 meta_files_a)"
check "R1 smoke identical" "ok" "$(field R1 smoke)"

# R2 relative invocation: byte-identical ELF, zero leak, clean metadata
check "R2 ELF byte-identical" "yes" "$(field R2 elf_match)"
check "R2 no baked Verilog leak (A)" "0" "$(field R2 v_leak_a)"
check "R2 no baked Verilog leak (B)" "0" "$(field R2 v_leak_b)"
check "R2 no C++ __FILE__ leak (A)" "0" "$(field R2 cpp_leak_a)"
check "R2 metadata free of abs path" "0" "$(field R2 meta_files_a)"
check "R2 smoke identical" "ok" "$(field R2 smoke)"

# R3 prefix-map alone: fixes the C++ channel but NOT the baked Verilog literal
check "R3 ELF still differs" "no" "$(field R3 elf_match)"
ge "R3 baked Verilog literal survives prefix-map (A)" 1 "$(field R3 v_leak_a)"
check "R3 C++ __FILE__ normalized by prefix-map (A)" "0" "$(field R3 cpp_leak_a)"
check "R3 smoke identical" "ok" "$(field R3 smoke)"

# R4 relative + debug + prefix-map: debug build also fully reproducible
check "R4 ELF byte-identical" "yes" "$(field R4 elf_match)"
check "R4 no baked Verilog leak (A)" "0" "$(field R4 v_leak_a)"
check "R4 no C++ __FILE__ leak (A)" "0" "$(field R4 cpp_leak_a)"
ge "R4 DWARF debug info present" 1 "$(field R4 debug_info)"
check "R4 DWARF comp_dir normalized to SRC" "yes" "$(field R4 dwarf_src_token)"
check "R4 smoke identical" "ok" "$(field R4 smoke)"

echo
echo "checks pass=$pass fail=$fail"
if [ "$fail" -ne 0 ]; then
    echo "VERIFY FAILED"
    exit 1
fi
echo "VERIFY ALL-OK"
