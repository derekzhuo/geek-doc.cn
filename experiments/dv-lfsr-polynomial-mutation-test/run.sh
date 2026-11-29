#!/usr/bin/env bash
set -euo pipefail
cd "$(dirname "$0")"
rm -rf build
mkdir -p build results
rm -f results/normal.log results/fault.log results/recovery.log
rm -f results/normal-seeds.csv results/normal-rings.csv
rm -f results/fault-seeds.csv results/fault-rings.csv
rm -f results/recovery-seeds.csv results/recovery-rings.csv
trap 'rm -rf build' EXIT

printf '%s\n' 'RUN make run'
printf '%s\n' 'REFERENCE node make_reference.mjs build'
node make_reference.mjs build

printf '%s\n' 'COMPILE normal: iverilog -g2012 -Wall -s tb_lfsr4 -o build/normal.vvp lfsr4.sv tb_lfsr4.sv'
iverilog -g2012 -Wall -s tb_lfsr4 -o build/normal.vvp lfsr4.sv tb_lfsr4.sv
printf '%s\n' 'RUN normal: vvp build/normal.vvp +SCOPE=all +CSV=results/normal-seeds.csv +RINGS=results/normal-rings.csv'
set +e
vvp build/normal.vvp +SCOPE=all +CSV=results/normal-seeds.csv +RINGS=results/normal-rings.csv > results/normal.log 2>&1
normal_exit=$?
set -e
cat results/normal.log
printf 'NORMAL_VVP_EXIT_CODE=%d\n' "$normal_exit"
test "$normal_exit" -eq 0
test -s results/normal.log
test -s results/normal-seeds.csv
test -s results/normal-rings.csv
diff -u expected/normal.log results/normal.log
node verify.mjs normal "$normal_exit" results/normal.log results/normal-seeds.csv results/normal-rings.csv

printf '%s\n' 'COMPILE fault: iverilog -g2012 -Wall -DBUG_INSERT_Q2_TAP -s tb_lfsr4 -o build/fault.vvp lfsr4.sv tb_lfsr4.sv'
iverilog -g2012 -Wall -DBUG_INSERT_Q2_TAP -s tb_lfsr4 -o build/fault.vvp lfsr4.sv tb_lfsr4.sv
printf '%s\n' 'RUN fault: vvp build/fault.vvp +SCOPE=primitive +CSV=results/fault-seeds.csv +RINGS=results/fault-rings.csv'
set +e
vvp build/fault.vvp +SCOPE=primitive +CSV=results/fault-seeds.csv +RINGS=results/fault-rings.csv > results/fault.log 2>&1
fault_exit=$?
set -e
cat results/fault.log
printf 'FAULT_VVP_EXIT_CODE=%d\n' "$fault_exit"
test "$fault_exit" -eq 1
test -s results/fault.log
test -s results/fault-seeds.csv
test -s results/fault-rings.csv
diff -u expected/fault.log results/fault.log
node verify.mjs fault "$fault_exit" results/fault.log results/fault-seeds.csv results/fault-rings.csv

printf '%s\n' 'COMPILE recovery: iverilog -g2012 -Wall -s tb_lfsr4 -o build/recovery.vvp lfsr4.sv tb_lfsr4.sv'
iverilog -g2012 -Wall -s tb_lfsr4 -o build/recovery.vvp lfsr4.sv tb_lfsr4.sv
printf '%s\n' 'RUN recovery: vvp build/recovery.vvp +SCOPE=all +CSV=results/recovery-seeds.csv +RINGS=results/recovery-rings.csv'
set +e
vvp build/recovery.vvp +SCOPE=all +CSV=results/recovery-seeds.csv +RINGS=results/recovery-rings.csv > results/recovery.log 2>&1
recovery_exit=$?
set -e
cat results/recovery.log
printf 'RECOVERY_VVP_EXIT_CODE=%d\n' "$recovery_exit"
test "$recovery_exit" -eq 0
test -s results/recovery.log
diff -u expected/recovery.log results/recovery.log
node verify.mjs recovery "$recovery_exit" results/recovery.log results/recovery-seeds.csv results/recovery-rings.csv
cmp results/normal.log results/recovery.log
cmp results/normal-seeds.csv results/recovery-seeds.csv
cmp results/normal-rings.csv results/recovery-rings.csv
printf '%s\n' 'NORMAL_RECOVERY_LOG_CMP=identical'
printf '%s\n' 'NORMAL_RECOVERY_SEED_CSV_CMP=identical'
printf '%s\n' 'NORMAL_RECOVERY_RING_CSV_CMP=identical'
printf '%s\n' 'FAULT_MUTATION_CAUGHT=yes inserted_tap=q2 primitive_reference=unchanged'
printf 'REGRESSION_PASS normal_exit=%d fault_exit=%d recovery_exit=%d normal_state_checks=358 normal_seed_checks=192\n' "$normal_exit" "$fault_exit" "$recovery_exit"
