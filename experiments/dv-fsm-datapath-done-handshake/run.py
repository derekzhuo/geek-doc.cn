import argparse
import os
import platform
import shlex
import subprocess
import sys
import xml.etree.ElementTree as ET
from pathlib import Path

import cocotb
from cocotb_tools.runner import get_runner


def main():
    parser = argparse.ArgumentParser()
    parser.add_argument("--name", required=True)
    parser.add_argument("--hold", type=int, choices=(0, 1), required=True)
    parser.add_argument("--fault", choices=(
        "BAD_LEVEL_START",
        "BAD_DONE_REPEAT",
        "BAD_DROP_REQUEST",
    ))
    parser.add_argument("--tests", required=True)
    args = parser.parse_args()

    root = Path(__file__).resolve().parent
    results = root / "results"
    events = results / "events"
    results.mkdir(exist_ok=True)
    events.mkdir(exist_ok=True)

    command = ["python3", str(Path(__file__).name)]
    command += [
        f"--{key.replace('_', '-')}={value}"
        for key, value in vars(args).items()
        if value is not None
    ]
    print("COMMAND:", shlex.join(command), flush=True)
    print(f"PYTHON: {platform.python_version()}", flush=True)
    print(f"COCOTB: {cocotb.__version__}", flush=True)
    version = subprocess.run(
        ["iverilog", "-V"], capture_output=True, text=True, check=False
    )
    if version.stdout:
        print("IVERILOG:", version.stdout.splitlines()[0], flush=True)

    runner = get_runner("icarus")
    build_dir = root / "sim_build" / args.name
    results_xml = results / f"{args.name}.xml"
    runner.build(
        sources=[root / "mul_top.sv"],
        hdl_toplevel="mul_top",
        build_dir=build_dir,
        always=True,
        build_args=["-g2012"],
        timescale=("1ns", "1ps"),
        parameters={"HOLD_DONE": args.hold},
        defines={args.fault: 1} if args.fault else {},
    )
    try:
        runner.test(
            hdl_toplevel="mul_top",
            test_module="test_mul_done",
            testcase=args.tests.split(","),
            seed=1,
            build_dir=build_dir,
            test_dir=build_dir,
            results_xml=str(results_xml),
            extra_env={
                "RUN_NAME": args.name,
                "EVENTS_DIR": str(events),
                "DONE_HOLD": str(args.hold),
            },
        )
    except Exception as exc:
        print(f"SIMULATION TEST FAILED: {type(exc).__name__}: {exc}", flush=True)
        return 1

    xml_root = ET.parse(results_xml).getroot()
    suites = xml_root.findall("testsuite") if xml_root.tag == "testsuites" else [xml_root]
    tests = sum(int(suite.attrib.get("tests", 0)) for suite in suites)
    failures = sum(int(suite.attrib.get("failures", 0)) for suite in suites)
    errors = sum(int(suite.attrib.get("errors", 0)) for suite in suites)
    skipped = sum(int(suite.attrib.get("skipped", 0)) for suite in suites)
    requested_tests = [name for name in args.tests.split(",") if name]
    print(
        f"RESULT_XML tests={tests} failures={failures} errors={errors} "
        f"skipped={skipped} requested={len(requested_tests)}",
        flush=True,
    )
    if (
        tests != len(requested_tests)
        or not requested_tests
        or failures
        or errors
        or skipped
    ):
        return 1
    return 0


if __name__ == "__main__":
    raise SystemExit(main())
