#!/usr/bin/env python3
"""Build both contracts and require an exact, non-zero fault-checker result."""

from pathlib import Path
import shlex
import shutil
import subprocess
import sys

ROOT = Path(__file__).resolve().parent
BUILD = ROOT / "build"
RESULTS = ROOT / "results"
EXPECTED_FAULT_LINES = [
    "STEP spec=saturation step=7 time_ns=75 tag=reverse_from_zero rst_n=1 en=1 dir_up=1 expected=1 actual=0 verdict=FAIL",
    "STEP spec=saturation step=30 time_ns=305 tag=reverse_from_max rst_n=1 en=1 dir_up=0 expected=14 actual=15 verdict=FAIL",
    "TEST_FAIL spec=saturation checks=55 errors=2 wrap_events=0 saturation_holds=2",
]


def execute(command, expected_returncode=0):
    print("+ " + shlex.join(str(part) for part in command), flush=True)
    result = subprocess.run(
        [str(part) for part in command],
        cwd=ROOT,
        text=True,
        stdout=subprocess.PIPE,
        stderr=subprocess.STDOUT,
    )
    if result.stdout:
        print(result.stdout, end="", flush=True)
    if result.returncode != expected_returncode:
        print(f"UNEXPECTED_EXIT command={command[0]} actual={result.returncode} expected={expected_returncode}")
        raise RuntimeError("command returned an unexpected status")
    return result.stdout


def compile_and_simulate(name, saturate, fault=False):
    output = Path("build") / f"{name}.vvp"
    command = [
        "iverilog", "-g2012", "-Wall", "-s", "tb_updown_counter",
        f"-Ptb_updown_counter.SATURATE={saturate}", "-o", output,
    ]
    if fault:
        command.append("-DBUG_SATURATION_STICKS_ON_REVERSE")
    command.extend(["updown_counter.sv", "tb_updown_counter.sv"])
    execute(command)
    trace = Path("build") / f"{name}.trace"
    execute([
        "vvp", output,
        "+VECTORS=vectors.txt", f"+TRACE={trace}",
    ])
    shutil.copyfile(ROOT / trace, RESULTS / f"{name}.trace")
    return trace


def check(spec, trace, expected_returncode=0):
    return execute([
        "python3", "reference_check.py", "--spec", spec,
        "--vectors", "vectors.txt", "--trace", trace,
    ], expected_returncode)


def main():
    BUILD.mkdir(exist_ok=True)
    RESULTS.mkdir(exist_ok=True)

    wrap_trace = compile_and_simulate("wrap", 0)
    saturation_trace = compile_and_simulate("saturation", 1)
    check("wrap", wrap_trace)
    check("saturation", saturation_trace)

    fault_trace = compile_and_simulate("fault_saturation", 1, fault=True)
    fault_output = check("saturation", fault_trace, expected_returncode=1)
    fault_lines = fault_output.splitlines()
    for expected in EXPECTED_FAULT_LINES:
        if expected not in fault_lines:
            print(f"MISSING_FAULT_EVIDENCE expected_line={expected}")
            return 1
    print("EXPECTED_FAULT_CONFIRMED raw_exit=1 checks=55 errors=2 first=step7_reverse_from_zero second=step30_reverse_from_max")
    print("ALL_PASS normal_specs=2 normal_checks=110 fault_checks=55 fault_errors=2")
    return 0


if __name__ == "__main__":
    try:
        sys.exit(main())
    except (RuntimeError, OSError) as error:
        print(f"RUN_ERROR {error}")
        sys.exit(1)
