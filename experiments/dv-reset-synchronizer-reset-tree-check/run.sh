#!/bin/bash
set -euo pipefail
cd "$(dirname "$0")"
mkdir -p build results
rm -f build/*.vvp build/*.tree.json build/*.tree.meta.json
rm -f results/normal.log results/fault.log results/recovery.log results/normal.csv results/fault.csv results/recovery.csv results/lint.log

printf '%s\n' 'RUN make run'
printf 'TOOL iverilog: '; iverilog -V 2>/dev/null | /usr/bin/head -n 1
printf 'TOOL verilator: '; verilator --version
printf 'TOOL node: '; node --version
verilator --version > results/lint.log

for top in reset_tree_direct reset_tree_one reset_tree_two; do
    printf 'LINT normal top=%s: verilator --lint-only -Wall [documented teaching-model waivers]\n' "$top"
    verilator --lint-only --quiet -Wall -Wno-DECLFILENAME -Wno-BLKSEQ -Wno-PROCASSINIT -Wno-UNSIGNED --top-module "$top" reset_tree_variants.sv >> results/lint.log 2>&1
    printf 'LINT_EXIT top=%s code=0\n' "$top"
done
printf '%s\n' 'LINT fault top=reset_tree_two: verilator --lint-only -Wall -DBUG_ONE_STAGE_ONLY [documented teaching-model waivers]'
verilator --lint-only --quiet -Wall -Wno-DECLFILENAME -Wno-BLKSEQ -Wno-PROCASSINIT -Wno-UNSIGNED -DBUG_ONE_STAGE_ONLY --top-module reset_tree_two reset_tree_variants.sv >> results/lint.log 2>&1
printf '%s\n' 'LINT_EXIT top=reset_tree_two_fault code=0'

printf '%s\n' 'STRUCTURE normal: verilator --json-only --top-module reset_tree_two'
verilator --json-only --quiet -Wall -Wno-DECLFILENAME -Wno-BLKSEQ -Wno-PROCASSINIT -Wno-UNSIGNED --json-only-output results/normal_two.tree.json --json-only-meta-output results/normal_two.tree.meta.json --top-module reset_tree_two reset_tree_variants.sv >> results/lint.log 2>&1
node check-structure.mjs normal results/normal_two.tree.json
printf '%s\n' 'STRUCTURE fault: verilator --json-only -DBUG_ONE_STAGE_ONLY --top-module reset_tree_two'
verilator --json-only --quiet -Wall -Wno-DECLFILENAME -Wno-BLKSEQ -Wno-PROCASSINIT -Wno-UNSIGNED -DBUG_ONE_STAGE_ONLY --json-only-output results/fault_two.tree.json --json-only-meta-output results/fault_two.tree.meta.json --top-module reset_tree_two reset_tree_variants.sv >> results/lint.log 2>&1
node check-structure.mjs fault results/fault_two.tree.json

printf '%s\n' 'COMPILE normal: iverilog -g2012 -Wall -s tb_reset_tree_sweep -o build/normal.vvp reset_tree_variants.sv tb_reset_tree_sweep.sv'
iverilog -g2012 -Wall -s tb_reset_tree_sweep -o build/normal.vvp reset_tree_variants.sv tb_reset_tree_sweep.sv
printf '%s\n' 'RUN normal: vvp build/normal.vvp'
set +e
vvp build/normal.vvp > results/normal.log 2>&1
normal_exit=$?
set -e
cat results/normal.log
printf 'NORMAL_VVP_EXIT_CODE=%d\n' "$normal_exit"
test "$normal_exit" -eq 0
test -s results/normal.log
diff -u expected/normal.log results/normal.log
node verify.mjs normal results/normal.log results/normal.csv

printf '%s\n' 'COMPILE fault: iverilog -g2012 -Wall -DBUG_ONE_STAGE_ONLY -s tb_reset_tree_sweep -o build/fault.vvp reset_tree_variants.sv tb_reset_tree_sweep.sv'
iverilog -g2012 -Wall -DBUG_ONE_STAGE_ONLY -s tb_reset_tree_sweep -o build/fault.vvp reset_tree_variants.sv tb_reset_tree_sweep.sv
printf '%s\n' 'RUN fault: vvp build/fault.vvp'
set +e
vvp build/fault.vvp > results/fault.log 2>&1
fault_exit=$?
set -e
cat results/fault.log
printf 'FAULT_VVP_EXIT_CODE=%d\n' "$fault_exit"
test "$fault_exit" -eq 1
test -s results/fault.log
diff -u expected/fault.log results/fault.log
node verify.mjs fault results/fault.log results/fault.csv

printf '%s\n' 'COMPILE recovery: iverilog -g2012 -Wall -DRECOVERY_RUN -s tb_reset_tree_sweep -o build/recovery.vvp reset_tree_variants.sv tb_reset_tree_sweep.sv'
iverilog -g2012 -Wall -DRECOVERY_RUN -s tb_reset_tree_sweep -o build/recovery.vvp reset_tree_variants.sv tb_reset_tree_sweep.sv
printf '%s\n' 'RUN recovery: vvp build/recovery.vvp'
set +e
vvp build/recovery.vvp > results/recovery.log 2>&1
recovery_exit=$?
set -e
cat results/recovery.log
printf 'RECOVERY_VVP_EXIT_CODE=%d\n' "$recovery_exit"
test "$recovery_exit" -eq 0
test -s results/recovery.log
diff -u expected/recovery.log results/recovery.log
node verify.mjs recovery results/recovery.log results/recovery.csv
cmp results/normal.log results/recovery.log
cmp results/normal.csv results/recovery.csv
printf '%s\n' 'FAULT_MUTATION_CAUGHT=yes differing_cases=1,2,3,4,5'
printf '%s\n' 'RECOVERY_COVERS_ORIGINAL_FAILURES=yes cases=1,2,3,4,5'
printf 'REGRESSION_PASS normal_exit=%d fault_exit=%d recovery_exit=%d checks=75 fault_errors=7 lint_tops=4\n' "$normal_exit" "$fault_exit" "$recovery_exit"
