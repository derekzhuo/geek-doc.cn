#!/usr/bin/env python3
"""Extract top-module cell counts and LUT input widths from Yosys JSON."""
import argparse
import collections
import csv
import json
import re


def int_param(cell, name):
    value = cell.get("parameters", {}).get(name, "0")
    if isinstance(value, int):
        return value
    value = str(value)
    if re.fullmatch(r"[01]+", value):
        return int(value, 2)
    return int(value, 0)


def select_module(data, requested_name):
    modules = data["modules"]
    if requested_name:
        return requested_name, modules[requested_name]
    candidates = [name for name in modules if not name.startswith("$")]
    if len(candidates) == 1:
        return candidates[0], modules[candidates[0]]
    raise SystemExit(f"multiple candidate modules; pass --top: {candidates}")


def main():
    parser = argparse.ArgumentParser()
    parser.add_argument("json_file", nargs="?")
    parser.add_argument("--top", required=True)
    parser.add_argument("--flow", required=True)
    parser.add_argument("--lut-max", required=True)
    parser.add_argument("--repeat", required=True)
    parser.add_argument("--check-log")
    parser.add_argument("--status", default="mapped")
    parser.add_argument("--detail", default="")
    parser.add_argument("--output", required=True)
    args = parser.parse_args()

    module_name = ""
    values = {key: "" for key in (
        "module", "cells_total", "lut_total", "lut_w1", "lut_w2",
        "lut_w3", "lut_w4", "other_cells", "cell_types_json",
    )}
    if args.json_file:
        with open(args.json_file, encoding="utf-8") as handle:
            data = json.load(handle)
        module_name, module = select_module(data, args.top)
        counts = collections.Counter(cell["type"] for cell in module["cells"].values())
        widths = collections.Counter()
        for cell in module["cells"].values():
            if cell["type"] == "$lut":
                widths[int_param(cell, "WIDTH")] += 1

        values.update({
            "module": module_name,
            "cells_total": sum(counts.values()),
            "lut_total": sum(widths.values()),
            "lut_w1": widths[1],
            "lut_w2": widths[2],
            "lut_w3": widths[3],
            "lut_w4": widths[4],
            "other_cells": sum(count for kind, count in counts.items() if kind != "$lut"),
            "cell_types_json": json.dumps(dict(sorted(counts.items())), ensure_ascii=False),
        })

    check_problems = ""
    if args.check_log:
        text = open(args.check_log, encoding="utf-8", errors="replace").read()
        matches = re.findall(r"Found and reported (\d+) problems", text)
        if not matches:
            raise SystemExit(f"missing check verdict in {args.check_log}")
        check_problems = max(int(value) for value in matches)

    row = {
        "flow": args.flow,
        "lut_max": args.lut_max,
        "repeat": args.repeat,
        "status": args.status,
        **values,
        "check_problems": check_problems,
        "detail": args.detail,
    }
    with open(args.output, "w", newline="", encoding="utf-8") as handle:
        writer = csv.DictWriter(handle, fieldnames=list(row))
        writer.writeheader()
        writer.writerow(row)


if __name__ == "__main__":
    main()
