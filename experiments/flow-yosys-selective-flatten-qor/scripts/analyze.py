#!/usr/bin/env python3
"""Summarize Yosys RTLIL JSON and the stat sections in per-mode logs."""

import csv
import json
import re
from collections import Counter
from pathlib import Path

ROOT = Path(__file__).resolve().parent.parent
RESULTS = ROOT / "results"
LOGS = ROOT / "logs"
MODES = ("hier", "partial", "full")


def clean(name):
    return name[1:] if name.startswith("\\") else name


def load(mode):
    with (RESULTS / f"{mode}.json").open(encoding="utf-8") as handle:
        data = json.load(handle)
    return {clean(name): value for name, value in data["modules"].items()}


def leaf_counts(modules, top="qor_top"):
    counts = Counter()
    hierarchy_refs = 0

    def visit(module_name):
        nonlocal hierarchy_refs
        module = modules[module_name]
        for cell in module["cells"].values():
            cell_type = clean(cell["type"])
            if cell_type in modules:
                hierarchy_refs += 1
                visit(cell_type)
            else:
                counts[cell_type] += 1

    visit(top)
    return counts, hierarchy_refs


def parse_stat(mode):
    rows = []
    problems = None
    scope = None
    for raw_line in (LOGS / f"{mode}.log").read_text(encoding="utf-8").splitlines():
        problem_match = re.search(r"Found and reported (\d+) problems", raw_line)
        if problem_match:
            problems = int(problem_match.group(1))
        match = re.match(r"=== (.+?) ===", raw_line)
        if match:
            scope = match.group(1)
            continue
        if scope is None:
            continue
        number_match = re.match(r"\s*Number of (wires|wire bits|cells):\s+(\d+)", raw_line)
        if number_match:
            rows.append({
                "mode": mode,
                "scope": scope,
                "metric": number_match.group(1),
                "value": int(number_match.group(2)),
            })
    return rows, problems


summary_rows = []
module_rows = []
visibility_rows = []
cell_type_rows = []
stat_rows = []

for mode in MODES:
    modules = load(mode)
    counts, hierarchy_refs = leaf_counts(modules)
    mode_stat_rows, check_problems = parse_stat(mode)
    stat_rows.extend(mode_stat_rows)

    design = {}
    design_scope = "design hierarchy"
    for row in mode_stat_rows:
        if row["scope"] == design_scope:
            design[row["metric"]] = row["value"]
    if not design:
        design_scope = "qor_top"
        for row in mode_stat_rows:
            if row["scope"] == design_scope:
                design[row["metric"]] = row["value"]

    summary_rows.append({
        "mode": mode,
        "module_count": len(modules),
        "modules": ";".join(sorted(modules)),
        "hierarchy_instance_cells": hierarchy_refs,
        "recursive_leaf_cells": sum(counts.values()),
        "stat_design_wires": design.get("wires", ""),
        "stat_design_wire_bits": design.get("wire bits", ""),
        "stat_design_cells": design.get("cells", ""),
        "stat_scope": design_scope,
        "check_problems": check_problems,
    })

    for module_name, module in sorted(modules.items()):
        local_types = Counter(clean(cell["type"]) for cell in module["cells"].values())
        module_rows.append({
            "mode": mode,
            "module": module_name,
            "json_netnames": len(module["netnames"]),
            "json_netname_bits": sum(len(net["bits"]) for net in module["netnames"].values()),
            "local_cells": len(module["cells"]),
            "local_hierarchy_refs": sum(1 for cell_type in local_types if cell_type in modules),
            "local_cell_types": ";".join(f"{key}x{value}" for key, value in sorted(local_types.items())),
        })

        for net_name, net in module["netnames"].items():
            short_name = clean(net_name)
            if any(token in short_name for token in ("acc_q", "arith_sum", "scaled")):
                visibility_rows.append({
                    "mode": mode,
                    "module": module_name,
                    "net": short_name,
                    "bits": len(net["bits"]),
                })

    for cell_type, count in sorted(counts.items()):
        cell_type_rows.append({"mode": mode, "cell_type": cell_type, "count": count})


def write_csv(path, rows, fieldnames):
    with path.open("w", encoding="utf-8", newline="") as handle:
        writer = csv.DictWriter(handle, fieldnames=fieldnames)
        writer.writeheader()
        writer.writerows(rows)


write_csv(RESULTS / "summary.csv", summary_rows, list(summary_rows[0]))
assert all(row["check_problems"] == 0 for row in summary_rows), "Yosys check reported problems"
assert all(row["recursive_leaf_cells"] == row["stat_design_cells"] for row in summary_rows), "cell accounting mismatch"
write_csv(RESULTS / "modules.csv", module_rows, list(module_rows[0]))
write_csv(RESULTS / "visibility.csv", visibility_rows, ["mode", "module", "net", "bits"])
write_csv(RESULTS / "cell_types.csv", cell_type_rows, ["mode", "cell_type", "count"])
write_csv(RESULTS / "stat_sections.csv", stat_rows, ["mode", "scope", "metric", "value"])

print("mode,modules,refs,leaf_cells,stat_wires,stat_wire_bits,stat_cells")
for row in summary_rows:
    print(",".join(str(row[key]) for key in (
        "mode", "module_count", "hierarchy_instance_cells", "recursive_leaf_cells",
        "stat_design_wires", "stat_design_wire_bits", "stat_design_cells",
    )))
