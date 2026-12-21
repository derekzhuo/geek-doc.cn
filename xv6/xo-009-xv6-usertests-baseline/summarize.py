#!/usr/bin/env python3
"""Validate three xo009 serial logs and emit CSV, JSON, Markdown, and run1.log."""

import argparse
import csv
import json
from pathlib import Path


def main():
    parser = argparse.ArgumentParser()
    parser.add_argument("--results", default="results")
    parser.add_argument("--cpus", default="1 2 4")
    args = parser.parse_args()
    results = Path(args.results)
    cpus_list = [int(value) for value in args.cpus.split()]

    inventory_path = results / "test-inventory.txt"
    inventory = []
    if inventory_path.exists():
        inventory = [
            line.strip().split(":", 1)[-1]
            for line in inventory_path.read_text(encoding="utf-8").splitlines()
            if line.strip()
        ]

    runs = []
    for cpus in cpus_list:
        path = results / f"cpus{cpus}.json"
        if not path.exists():
            runs.append({"cpus": cpus, "status": "missing"})
            continue
        run = json.loads(path.read_text(encoding="utf-8"))
        run["missing_tests"] = [
            name for name in inventory if name not in run.get("outcomes", {})
        ]
        run["unexpected_tests"] = [
            name for name in run.get("test_order", []) if name not in inventory
        ]
        run["inventory_match"] = (
            not run["missing_tests"]
            and not run["unexpected_tests"]
            and len(run.get("test_order", [])) == len(inventory)
        )
        runs.append(run)

    all_passed = all(
        run.get("status") == "passed"
        and run.get("tests_ok") == len(inventory)
        and run.get("inventory_match", False)
        and not run.get("tests_failed")
        and not run.get("tests_unfinished")
        for run in runs
    )

    document = {
        "expected_tests": len(inventory),
        "test_inventory": inventory,
        "all_passed": all_passed,
        "runs": runs,
    }
    (results / "summary.json").write_text(
        json.dumps(document, ensure_ascii=False, indent=2) + "\n",
        encoding="utf-8",
    )

    fields = [
        "cpus", "status", "tests_started", "tests_ok", "tests_failed",
        "tests_unfinished", "test_phase_seconds", "qemu_wall_seconds",
        "session_wall_seconds", "docker_exit_status", "inventory_match",
    ]
    with (results / "summary.csv").open("w", newline="", encoding="utf-8") as handle:
        writer = csv.DictWriter(handle, fieldnames=fields, extrasaction="ignore")
        writer.writeheader()
        for run in runs:
            row = dict(run)
            timing = run.get("timing") or {}
            row["qemu_wall_seconds"] = (
                timing.get("qemu_wall_ms", 0) / 1000
                if timing.get("qemu_wall_ms") is not None else ""
            )
            writer.writerow(row)

    lines = [
        "# usertests baseline results",
        "",
        f"- Expected test entries: {len(inventory)}",
        f"- All runs complete and match inventory: {str(all_passed).lower()}",
        "- test_phase_seconds: from sending `usertests` to observing the terminal result marker.",
        "- qemu_wall_seconds: inside the container around `make qemu`, including boot and shutdown.",
        "- session_wall_seconds: host-side Docker/PTY session, including container startup.",
        "",
        "| CPUS | status | OK | failed | unfinished | test phase s | QEMU wall s |",
        "|---:|---|---:|---:|---:|---:|---:|",
    ]
    for run in runs:
        timing = run.get("timing") or {}
        qemu_wall = timing.get("qemu_wall_ms")
        lines.append(
            "| {cpus} | {status} | {ok} | {failed} | {unfinished} | {phase} | {wall} |".format(
                cpus=run.get("cpus", ""),
                status=run.get("status", "missing"),
                ok=run.get("tests_ok", ""),
                failed=run.get("tests_failed", ""),
                unfinished=run.get("tests_unfinished", ""),
                phase=run.get("test_phase_seconds", ""),
                wall=f"{qemu_wall / 1000:.3f}" if qemu_wall is not None else "",
            )
        )
    (results / "summary.md").write_text("\n".join(lines) + "\n", encoding="utf-8")

    aggregate = results / "run1.log"
    with aggregate.open("wb") as output:
        for name in ("environment.log", "build.log"):
            path = results / name
            if path.exists():
                output.write(f"\n===== {name} =====\n".encode())
                output.write(path.read_bytes())
        for cpus in cpus_list:
            path = results / f"cpus{cpus}.log"
            if path.exists():
                output.write(f"\n===== cpus{cpus}.log =====\n".encode())
                output.write(path.read_bytes())

    print("\n".join(lines))
    return 0


if __name__ == "__main__":
    raise SystemExit(main())
