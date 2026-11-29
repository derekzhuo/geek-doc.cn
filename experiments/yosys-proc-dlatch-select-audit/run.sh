#!/usr/bin/env bash
set -uo pipefail

mkdir -p results
status=0

echo "== tool =="
yosys --version

run_case() {
    local name="$1"
    local expected="$2"
    local log="results/${name}.log"
    echo
    echo "== case: ${name} (expected exit ${expected}) =="
    echo "+ yosys -s ${name}.ys"
    yosys -s "${name}.ys" >"${log}" 2>&1
    local rc=$?
    cat "${log}"
    echo "EXIT_CODE[${name}]=${rc}"
    if [ "${rc}" -ne "${expected}" ]; then
        status=1
    fi
}

run_case native_incomplete 1
run_case incomplete 0
run_case complete 0
run_case mutant_wrong_data 0

echo
echo "== selected-cell audit =="
echo "incomplete selected dlatch cells:"
grep -E '^  cell \$dlatch ' results/incomplete.log | sort -u || true
echo "complete selected dlatch cells:"
grep -E '^  cell \$dlatch ' results/complete.log | sort -u || true

grep -q 'ERROR: Latch inferred for signal' results/native_incomplete.log || status=1
[ -s results/incomplete_selected.svg ] || status=1

echo
echo "== selected dlatch width and port assertions =="
python3 assert_dump.py results/incomplete_cone.il
port_rc=$?
echo "EXIT_CODE[port_assertions]=${port_rc}"
if [ "${port_rc}" -ne 0 ]; then
    status=1
fi

echo
echo "== mutation check: inverted D must be rejected =="
python3 assert_dump.py results/mutant_wrong_data_cone.il >results/mutant_wrong_data_assert.log 2>&1
mutant_rc=$?
cat results/mutant_wrong_data_assert.log
echo "EXIT_CODE[mutant_assertions]=${mutant_rc} (expected nonzero)"
if [ "${mutant_rc}" -eq 0 ]; then
    echo "MUTATION_CHECK: FAIL (wrong D was accepted)"
    status=1
else
    echo "MUTATION_CHECK: PASS (wrong D was rejected)"
fi

if [ "${status}" -eq 0 ]; then
    echo "RESULT: PASS (native rejection, exact ports, empty fixed selection, mutation rejected)"
else
    echo "RESULT: FAIL"
fi
echo "EXIT_CODE[run]=${status}"
exit "${status}"
