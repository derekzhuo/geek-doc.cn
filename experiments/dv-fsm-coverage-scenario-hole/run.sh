#!/usr/bin/env bash
set -u
cd "$(dirname "$0")"
PYTHON="${PYTHON:-.venv/bin/python}"

"$PYTHON" run.py baseline
baseline_sim=$?
"$PYTHON" check_coverage.py results/baseline.json
baseline_check=$?

"$PYTHON" -c 'import json; from pathlib import Path; source = Path("results/baseline.json"); data = json.loads(source.read_text()); data["scenario_hits"] = 1; Path("results/baseline_tampered.json").write_text(json.dumps(data, indent=2) + "\n")'
"$PYTHON" check_coverage.py results/baseline_tampered.json
tampered_check=$?
"$PYTHON" test_checker.py
selftest=$?

"$PYTHON" run.py full
full_sim=$?
"$PYTHON" check_coverage.py results/full.json
full_check=$?

printf 'RAW_COCOTB_EXIT baseline=%d full=%d\n' "$baseline_sim" "$full_sim"
printf 'RAW_CHECK_EXIT baseline=%d full=%d\n' "$baseline_check" "$full_check"
printf 'RAW_TAMPERED_CHECK_EXIT=%d RAW_CHECKER_SELFTEST_EXIT=%d\n' "$tampered_check" "$selftest"

if [[ $baseline_sim -eq 0 && $baseline_check -eq 2 && $tampered_check -eq 3 && $selftest -eq 0 && $full_sim -eq 0 && $full_check -eq 0 ]]; then
    printf 'FINAL PASS expected baseline gap reproduced; checker mutations rejected; supplemented scenario closed\n'
    exit 0
fi
printf 'FINAL FAIL unexpected simulation, checker mutation, or coverage exit status\n'
exit 1
