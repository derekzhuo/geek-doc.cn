#!/bin/bash
set -euo pipefail
cd "$(dirname "$0")"
rm -rf build results
mkdir -p build results
RUN_ID="nested-ternary-v1"

echo "COMMAND bash run.sh"

echo "COMMAND iverilog -g2012 -s tb_nested -o build/tb_nested.vvp rtl_variants.v fixed_oracle.v tb_nested.sv"
iverilog -g2012 -s tb_nested -o build/tb_nested.vvp rtl_variants.v fixed_oracle.v tb_nested.sv
echo "COMMAND vvp build/tb_nested.vvp +RUN_ID=$RUN_ID"
vvp build/tb_nested.vvp +RUN_ID="$RUN_ID" | tee results/rtl_sim.log
python3 validate_results.py results/rtl_results.tsv "$RUN_ID" | tee results/validation.log

echo "COMMAND yosys -s equiv.ys"
yosys -s equiv.ys > results/yosys.log 2>&1
grep -E "Number of cells:|\\\$(mux|pmux)|SUCCESS|FAIL|Assert failed|model found" results/yosys.log || true
grep -q "SAT proof finished - no model found: SUCCESS!" results/yosys.log
grep -q "SAT proof finished - model found: FAIL!" results/yosys.log

python3 - "$RUN_ID" <<'PY'
import pathlib
import subprocess
import sys
run_id = sys.argv[1]
base = pathlib.Path("results/rtl_results.tsv").read_text()
controls = []
stale = base.replace(f"run_id={run_id}", "run_id=stale-run", 1)
controls.append(("stale", stale, f"STALE_RUN_ID: expected={run_id} actual=stale-run"))
first = next(line for line in base.splitlines() if line.startswith("RESULT "))
lines = base.splitlines()
lines.insert(1, first)
controls.append(("duplicate", "\n".join(lines) + "\n", "DUPLICATE_RESULT: suite=two_state vector=0"))
controls.append(("truncated", "\n".join(base.splitlines()[:-1]) + "\n", "TRUNCATED_RESULT: missing final COMPLETE record"))
for name, content, expected in controls:
    path = pathlib.Path(f"results/negative_{name}.tsv")
    path.write_text(content)
    proc = subprocess.run(["python3", "validate_results.py", str(path), run_id], text=True, capture_output=True)
    actual = proc.stdout.strip()
    if proc.returncode != 1 or actual != expected:
        print(f"NEGATIVE_CONTROL_FAIL name={name} expected={expected} actual={actual} exit={proc.returncode}")
        sys.exit(1)
    print(f"NEGATIVE_CONTROL_PASS name={name} diagnostic={actual} exit=1")
PY

echo "RUN_PASS two_state=32 four_state=8 fault_mismatches=4 recovered=32 equivalence_proofs=2 fault_counterexample=1 negative_controls=3"
