#!/usr/bin/env python3
"""Validate raw command logs and recompute all simulation outcomes."""

import argparse
import copy
import json
import re
import shutil
import sys
import tempfile
from pathlib import Path

EXPECTED_EXIT = {
    "version_iverilog": 0,
    "version_vvp": 0,
    "version_yosys": 0,
    "version_python": 0,
    "compile_delay": 0,
    "sim_delay": 0,
    "synth_delay": 0,
    "synth_tb": 1,
    "compile_counter": 0,
    "sim_counter": 0,
    "synth_counter": 0,
    "compile_delay_netlist": 0,
    "sim_delay_netlist": 1,
    "compile_counter_netlist": 0,
    "sim_counter_netlist": 0,
    "compile_counter_fault": 0,
    "sim_counter_fault": 1,
    "sim_counter_recovery": 0,
    "negative_checks": 0,
}

PASS_SIMS = {
    "sim_delay",
    "sim_counter",
    "sim_counter_netlist",
    "sim_counter_recovery",
}
CHECK_RE = re.compile(
    r"CHECK sample=(\d+) time_ns=(\d+) expected=([01]) "
    r"dut=([01]) stimulus=([01]) (PASS|FAIL)"
)
SUMMARY_RE = re.compile(r"SUMMARY checks=(\d+) passed=(\d+) failed=(\d+)")
RAW_RE = re.compile(r"^RAW id=([A-Za-z0-9_]+) exit=(\d+)$", re.MULTILINE)
NEGATIVE_CASES = [
    "empty_delay_simulation",
    "false_pass_status",
    "hide_delay_netlist_failure",
    "remove_delay_diagnostic",
    "hide_tb_synthesis_failure",
    "remove_recovery",
    "break_run_binding",
    "hide_counter_fault",
]


class ValidationError(Exception):
    pass


def require(condition, message):
    if not condition:
        raise ValidationError(message)


def read_nonempty(path):
    require(path.is_file(), f"missing log: {path.name}")
    text = path.read_text(encoding="utf-8")
    require(bool(text.strip()), f"empty log: {path.name}")
    return text


def validate_simulation(name, text):
    matches = CHECK_RE.findall(text)
    require(len(matches) == 4, f"{name}: expected four CHECK rows, got {len(matches)}")
    expected_values = [1, 1, 0, 0]
    expected_failures = {
        "sim_delay_netlist": {0, 1},
        "sim_counter_fault": {1},
    }.get(name, set())
    passed = 0
    failed = 0
    for index, row in enumerate(matches):
        sample, time_ns, expected, dut, stimulus, status = row
        sample = int(sample)
        require(sample == index, f"{name}: sample sequence changed")
        require(int(time_ns) == (index + 1) * 10, f"{name}: sample time changed")
        require(int(expected) == expected_values[index], f"{name}: independent expectation changed")
        calculated = "PASS" if int(dut) == expected_values[index] and int(stimulus) == expected_values[index] else "FAIL"
        require(status == calculated, f"{name}: CHECK status disagrees with values at sample {index}")
        expected_status = "FAIL" if index in expected_failures else "PASS"
        require(status == expected_status, f"{name}: unexpected status at sample {index}")
        if name in expected_failures and index in expected_failures:
            require(dut == "0" and stimulus == "1", f"{name}: core mismatch evidence missing")
        passed += status == "PASS"
        failed += status == "FAIL"
    summaries = SUMMARY_RE.findall(text)
    require(len(summaries) == 1, f"{name}: missing or duplicate SUMMARY")
    require(tuple(map(int, summaries[0])) == (4, passed, failed), f"{name}: SUMMARY cannot be recomputed")
    if name in PASS_SIMS:
        require(failed == 0, f"{name}: passing path contains failure")
    return {"checks": 4, "passed": passed, "failed": failed}


def validate(results, require_negative=False):
    run_env = read_nonempty(results / "run.env")
    run_match = re.fullmatch(r"RUN_ID=([A-Za-z0-9-]+)\n", run_env)
    require(run_match is not None, "invalid run.env")
    run_id = run_match.group(1)
    logs = {}
    exits = {}
    for command_id, expected_exit in EXPECTED_EXIT.items():
        if command_id == "negative_checks" and not require_negative:
            continue
        text = read_nonempty(results / f"{command_id}.log")
        logs[command_id] = text
        require(f"RUN id={run_id} command={command_id}\n" in text, f"{command_id}: run binding missing")
        require(re.search(r"^COMMAND=.+$", text, re.MULTILINE) is not None, f"{command_id}: command missing")
        raw = RAW_RE.findall(text)
        require(len(raw) == 1 and raw[0][0] == command_id, f"{command_id}: RAW record missing")
        actual_exit = int(raw[0][1])
        require(actual_exit == expected_exit, f"{command_id}: exit {actual_exit}, expected {expected_exit}")
        exits[command_id] = actual_exit

    simulation = {}
    for name in PASS_SIMS | {"sim_delay_netlist", "sim_counter_fault"}:
        simulation[name] = validate_simulation(name, logs[name])

    require("Ignoring delay in process" in logs["synth_delay"], "delay warning missing")
    require("ERROR:" in logs["synth_tb"], "TB synthesis diagnostic missing")
    require("tb_compare.v" in logs["synth_tb"], "TB diagnostic does not identify source")

    cell_counts = {}
    for name in ("delay", "counter"):
        path = results / f"{name}_synth.json"
        require(path.is_file(), f"missing {path.name}")
        data = json.loads(path.read_text(encoding="utf-8"))
        modules = data.get("modules", {})
        require(len(modules) == 1, f"{name}: unexpected synthesized module count")
        module = next(iter(modules.values()))
        cell_counts[name] = len(module.get("cells", {}))
    require(cell_counts["delay"] == 0, "delay DUT should optimize to no sequential pulse generator")
    require(cell_counts["counter"] > 0, "counter DUT has no synthesized state or logic")

    if require_negative:
        negative = logs["negative_checks"]
        for case in NEGATIVE_CASES:
            require(f"NEGATIVE case={case} rejected=1" in negative, f"negative case missing: {case}")
        require("NEGATIVE_SUMMARY cases=8 rejected=8 PASS" in negative, "negative summary invalid")

    return {
        "run_id": run_id,
        "exits": exits,
        "simulation": simulation,
        "synth_cell_counts": cell_counts,
        "negative_cases": NEGATIVE_CASES if require_negative else [],
    }


def mutate_file(path, old, new):
    text = path.read_text(encoding="utf-8")
    require(old in text, f"self-test setup cannot find text in {path.name}")
    path.write_text(text.replace(old, new, 1), encoding="utf-8")


def self_test(results):
    baseline = validate(results, require_negative=False)
    for case in NEGATIVE_CASES:
        with tempfile.TemporaryDirectory(prefix="dv-delay-negative-") as temp:
            clone = Path(temp) / "results"
            shutil.copytree(results, clone)
            if case == "empty_delay_simulation":
                (clone / "sim_delay.log").write_text("", encoding="utf-8")
            elif case == "false_pass_status":
                mutate_file(clone / "sim_delay.log", "stimulus=1 PASS", "stimulus=0 PASS")
            elif case == "hide_delay_netlist_failure":
                mutate_file(clone / "sim_delay_netlist.log", "RAW id=sim_delay_netlist exit=1", "RAW id=sim_delay_netlist exit=0")
            elif case == "remove_delay_diagnostic":
                lines = (clone / "synth_delay.log").read_text(encoding="utf-8").splitlines()
                lines = [line for line in lines if "Ignoring delay in process" not in line]
                (clone / "synth_delay.log").write_text("\n".join(lines) + "\n", encoding="utf-8")
            elif case == "hide_tb_synthesis_failure":
                mutate_file(clone / "synth_tb.log", "RAW id=synth_tb exit=1", "RAW id=synth_tb exit=0")
            elif case == "remove_recovery":
                (clone / "sim_counter_recovery.log").unlink()
            elif case == "break_run_binding":
                mutate_file(clone / "sim_counter.log", f"RUN id={baseline['run_id']} command=sim_counter", "RUN id=other-run command=sim_counter")
            elif case == "hide_counter_fault":
                mutate_file(clone / "sim_counter_fault.log", "stimulus=1 FAIL", "stimulus=1 PASS")
            try:
                validate(clone, require_negative=False)
            except (ValidationError, json.JSONDecodeError) as error:
                print(f"NEGATIVE case={case} rejected=1 detail={error}")
            else:
                raise ValidationError(f"negative case was accepted: {case}")
    print("NEGATIVE_SUMMARY cases=8 rejected=8 PASS")
    return 0


def main():
    parser = argparse.ArgumentParser()
    parser.add_argument("--results", type=Path, default=Path("results"))
    parser.add_argument("--self-test", action="store_true")
    parser.add_argument("--require-negative", action="store_true")
    args = parser.parse_args()
    try:
        if args.self_test:
            return self_test(args.results)
        report = validate(args.results, require_negative=args.require_negative)
        lines = ["command_id\texit"]
        lines.extend(f"{key}\t{value}" for key, value in report["exits"].items())
        (args.results / "summary.tsv").write_text("\n".join(lines) + "\n", encoding="utf-8")
        (args.results / "result.json").write_text(json.dumps(report, indent=2, sort_keys=True) + "\n", encoding="utf-8")
        print(f"RESULT run_id={report['run_id']} simulations={len(report['simulation'])} "
              f"delay_cells={report['synth_cell_counts']['delay']} "
              f"counter_cells={report['synth_cell_counts']['counter']} "
              f"negative_cases={len(report['negative_cases'])} PASS")
        return 0
    except (ValidationError, json.JSONDecodeError) as error:
        print(f"RESULT FAIL reason={error}", file=sys.stderr)
        return 1


if __name__ == "__main__":
    sys.exit(main())
