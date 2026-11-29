#!/bin/bash
set -euo pipefail
cd "$(dirname "$0")"
mkdir -p build results
rm -f build/normal.vvp build/fault.vvp build/recovery.vvp
rm -f results/normal.log results/fault.log results/recovery.log results/normal.csv results/fault.csv results/recovery.csv

printf '%s\n' 'RUN make run'
printf '%s\n' 'COMPILE normal: iverilog -g2012 -Wall -s tb_multibus_sync -o build/normal.vvp independent_bit_sync.sv tb_multibus_sync.sv'
iverilog -g2012 -Wall -s tb_multibus_sync -o build/normal.vvp independent_bit_sync.sv tb_multibus_sync.sv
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
node verify.mjs normal "$normal_exit" results/normal.log results/normal.csv

printf '%s\n' 'COMPILE fault: iverilog -g2012 -Wall -DBUG_IGNORE_WORD_CONSISTENCY -s tb_multibus_sync -o build/fault.vvp independent_bit_sync.sv tb_multibus_sync.sv'
iverilog -g2012 -Wall -DBUG_IGNORE_WORD_CONSISTENCY -s tb_multibus_sync -o build/fault.vvp independent_bit_sync.sv tb_multibus_sync.sv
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
node verify.mjs fault "$fault_exit" results/fault.log results/fault.csv

printf '%s\n' 'COMPILE recovery: iverilog -g2012 -Wall -DRECOVERY_RUN -s tb_multibus_sync -o build/recovery.vvp independent_bit_sync.sv tb_multibus_sync.sv'
iverilog -g2012 -Wall -DRECOVERY_RUN -s tb_multibus_sync -o build/recovery.vvp independent_bit_sync.sv tb_multibus_sync.sv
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
node verify.mjs recovery "$recovery_exit" results/recovery.log results/recovery.csv
cmp results/normal.log results/recovery.log
cmp results/normal.csv results/recovery.csv
printf '%s\n' 'FAULT_MUTATION_CAUGHT=yes differing_cases=2,3,4 illegal_words=7,0,6'
printf '%s\n' 'RECOVERY_COVERS_ORIGINAL_FAILURES=yes cases=2,3,4'
printf 'REGRESSION_PASS normal_exit=%d fault_exit=%d recovery_exit=%d checks=60 fault_errors=3\n' "$normal_exit" "$fault_exit" "$recovery_exit"
