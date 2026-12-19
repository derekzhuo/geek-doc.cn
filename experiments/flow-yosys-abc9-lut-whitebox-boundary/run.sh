#!/usr/bin/env bash
# Run inside geek-eda:xv6 (linux/amd64), whose Yosys is 0.33.
set -euo pipefail
cd "$(dirname "$0")"
mkdir -p build logs results

YOSYS="${YOSYS:-yosys}"
"$YOSYS" -V | grep -q '^Yosys 0\.33 ' || {
    echo "This experiment requires Yosys 0.33; refusing to substitute another version." >&2
    "$YOSYS" -V >&2
    exit 2
}

rm -rf build/* logs/* results/*
exec > >(tee logs/run-all.log) 2>&1

echo "spec.cmd: bash run.sh"
echo "experiment: flow-yosys-abc9-lut-whitebox-boundary"
date -u '+utc_time: %Y-%m-%dT%H:%M:%SZ'
"$YOSYS" -V
"$YOSYS" -Q -T -p 'help abc9; help miter; help sat' > logs/capabilities.log 2>&1

PREP='read_verilog rtl/lut_demo.v; hierarchy -check -top lut_demo; proc; opt; flatten; techmap; opt'
"$YOSYS" -Q -T -p "${PREP}; check; stat; write_json build/lut_pre.json; write_verilog -noattr build/lut_pre.v" \
    | tee logs/pre.log

run_mapping() {
    local case_name="$1" flow="$2" lut_max="$3" repeat="$4" map_cmd="$5"
    echo "spec.cmd: bash run.sh # ${case_name}"
    local rc=0
    "$YOSYS" -Q -T -p "read_json build/lut_pre.json; check; stat; ${map_cmd}; opt_clean; check; stat; write_json build/${case_name}.json; write_verilog -noattr build/${case_name}.v" \
        | tee "logs/${case_name}.log" || rc=$?
    if [[ "$lut_max" == "1" && "$rc" -ne 0 ]] && grep -q 'Incorrect LUT size (1)' "logs/${case_name}.log"; then
        python3 scripts/extract_stats.py \
            --top lut_demo --flow "$flow" --lut-max "$lut_max" --repeat "$repeat" \
            --status rejected_by_abc \
            --detail 'ABC Error: Incorrect LUT size (1); no mapped netlist generated; no post-map check' \
            --output "results/${case_name}.csv"
        return
    fi
    if [[ "$rc" -ne 0 ]]; then
        return "$rc"
    fi
    python3 scripts/extract_stats.py "build/${case_name}.json" \
        --top lut_demo --flow "$flow" --lut-max "$lut_max" --repeat "$repeat" \
        --check-log "logs/${case_name}.log" \
        --output "results/${case_name}.csv"
}

for repeat in 1 2 3; do
    run_mapping "abc_r${repeat}" abc na "$repeat" 'abc'
    for width in 1 2 3 4; do
        run_mapping "abc9_w${width}_r${repeat}" "abc9_lut${width}" "$width" "$repeat" \
            "abc9 -lut ${width}"
    done
done

python3 - <<'PY'
import csv
import glob

rows = []
for path in sorted(glob.glob("results/abc_r*.csv") + glob.glob("results/abc9_w*_r*.csv")):
    with open(path, newline="", encoding="utf-8") as handle:
        rows.extend(csv.DictReader(handle))
with open("results/lut_runs.csv", "w", newline="", encoding="utf-8") as handle:
    writer = csv.DictWriter(handle, fieldnames=list(rows[0]))
    writer.writeheader()
    writer.writerows(rows)
print(f"merged {len(rows)} mapping runs into results/lut_runs.csv")
PY

run_equiv() {
    local case_name="$1"
    local cmd="read_json build/lut_pre.json; design -stash gold; read_json build/${case_name}.json; design -stash gate; design -copy-from gold -as gold lut_demo; design -copy-from gate -as gate lut_demo; miter -equiv -flatten gold gate miter; sat -verify -prove trigger 0 -show-inputs -show-outputs miter"
    echo "spec.cmd: bash run.sh # equivalence ${case_name}"
    "$YOSYS" -Q -T -p "$cmd" | tee "logs/equiv_${case_name}.log"
}

for case_name in abc_r1 abc9_w2_r1 abc9_w3_r1 abc9_w4_r1; do
    run_equiv "$case_name"
done

python3 - <<'PY'
import csv
import glob
import re

rows = []
for path in sorted(glob.glob("logs/equiv_*.log")):
    text = open(path, encoding="utf-8", errors="replace").read()
    match = re.search(r"SAT proof finished - (no model found: SUCCESS!|model found: FAIL!)", text)
    if not match:
        raise SystemExit(f"missing SAT verdict in {path}")
    rows.append({
        "case": path.removeprefix("logs/equiv_").removesuffix(".log"),
        "verdict": match.group(1),
        "log": path,
    })
with open("results/equivalence.csv", "w", newline="", encoding="utf-8") as handle:
    writer = csv.DictWriter(handle, fieldnames=["case", "verdict", "log"])
    writer.writeheader()
    writer.writerows(rows)
for row in rows:
    print(f"equivalence {row['case']}: {row['verdict']}")
PY

# Automatic box preparation: no -box argument.
echo "spec.cmd: bash run.sh # whitebox automatic"
"$YOSYS" -Q -T -p "read_verilog -specify rtl/custom_pass_box.v rtl/box_demo.v; hierarchy -check -top whitebox_demo; proc; opt; flatten; techmap; opt; abc9 -lut 4; opt_clean; check; stat; write_json build/whitebox_auto.json; write_verilog -noattr build/whitebox_auto.v" \
    | tee logs/whitebox_auto.log
python3 scripts/extract_stats.py build/whitebox_auto.json \
    --top whitebox_demo --flow whitebox_auto --lut-max 4 --repeat 1 --check-log logs/whitebox_auto.log \
    --output results/whitebox_auto.csv

# Explicit external box library. abc9_box_id=1 is present in the RTL variant;
# supplying -box skips automatic box-library generation.
echo "spec.cmd: bash run.sh # whitebox explicit box"
"$YOSYS" -Q -T -p "read_verilog -specify rtl/custom_pass_box_id.v rtl/box_demo.v; hierarchy -check -top whitebox_demo; proc; opt; flatten; techmap; opt; abc9 -lut 4 -box box/custom_pass_box.box; opt_clean; check; stat; write_json build/whitebox_explicit.json; write_verilog -noattr build/whitebox_explicit.v" \
    | tee logs/whitebox_explicit.log
python3 scripts/extract_stats.py build/whitebox_explicit.json \
    --top whitebox_demo --flow whitebox_explicit --lut-max 4 --repeat 1 --check-log logs/whitebox_explicit.log \
    --output results/whitebox_explicit.csv

# An explicitly declared blackbox is a boundary, not an ABC9 box.
echo "spec.cmd: bash run.sh # blackbox residual"
"$YOSYS" -Q -T -p "read_verilog rtl/blackbox_demo.v; hierarchy -check -top blackbox_demo; proc; opt; flatten; techmap; opt; check; stat; write_json build/blackbox_pre.json; abc9 -lut 4; opt_clean; check; stat; write_json build/blackbox_post.json; write_verilog -noattr build/blackbox_post.v" \
    | tee logs/blackbox.log
python3 scripts/extract_stats.py build/blackbox_pre.json \
    --top blackbox_demo --flow blackbox_pre --lut-max 4 --repeat 1 --check-log logs/blackbox.log \
    --output results/blackbox_pre.csv
python3 scripts/extract_stats.py build/blackbox_post.json \
    --top blackbox_demo --flow blackbox_post --lut-max 4 --repeat 1 --check-log logs/blackbox.log \
    --output results/blackbox_post.csv

# A missing module definition fails during hierarchy; it is not a mapped residual.
echo "spec.cmd: bash run.sh # unresolved module negative control"
unresolved_rc=0
"$YOSYS" -Q -T -p "read_verilog rtl/unresolved_demo.v; hierarchy -check -top unresolved_demo" 2>&1 \
    | tee logs/unresolved_module.log || unresolved_rc=$?
if [[ "$unresolved_rc" -eq 0 ]] || ! grep -q 'referenced in module' logs/unresolved_module.log || ! grep -q 'is not part of the design' logs/unresolved_module.log; then
    echo "unexpected unresolved-module result: rc=$unresolved_rc" >&2
    exit 1
fi
printf 'status=rejected_by_hierarchy\nmissing_module=external_macro\nlog=logs/unresolved_module.log\n' \
    > results/unresolved_module.txt

python3 - <<'PY'
import csv

paths = [
    "results/whitebox_auto.csv",
    "results/whitebox_explicit.csv",
    "results/blackbox_pre.csv",
    "results/blackbox_post.csv",
]
rows = []
for path in paths:
    with open(path, newline="", encoding="utf-8") as handle:
        rows.extend(csv.DictReader(handle))
with open("results/boundary_cells.csv", "w", newline="", encoding="utf-8") as handle:
    writer = csv.DictWriter(handle, fieldnames=list(rows[0]))
    writer.writeheader()
    writer.writerows(rows)
print("whitebox/blackbox cell inventory written to results/boundary_cells.csv")
PY

echo "ALL_EXPERIMENT_COMMANDS_COMPLETE"
