#!/usr/bin/env python3
"""Run normal and faulty RTL, then classify exact checker signatures."""

import subprocess
import sys
import tempfile
from pathlib import Path

ROOT = Path(__file__).resolve().parent
LOGS = ROOT / "logs"
NORMAL_SUMMARY = "TEST_SUMMARY cycles=3849 checks=3849 target=1280 errors=0"
FAULT_SUMMARY = "TEST_SUMMARY cycles=3849 checks=3849 target=1280 errors=9"
FAULT_DIAG = (
    "DIAG reload_race count=9 rst=0 load=1 en=1 "
    "load_value=1 expected=1 got=0"
)


def run_command(args):
    return subprocess.run(
        args,
        cwd=ROOT,
        stdout=subprocess.PIPE,
        stderr=subprocess.STDOUT,
        text=True,
        check=False,
    )


def require(condition, message):
    if not condition:
        print(f"REGRESSION_FAIL {message}")
        raise SystemExit(1)


def main():
    LOGS.mkdir(exist_ok=True)
    print("$ python3 run.py", flush=True)
    with tempfile.TemporaryDirectory(prefix="mod10-counter-") as temp_dir:
        temp = Path(temp_dir)
        vectors = temp / "vectors.txt"
        generated = run_command([sys.executable, "gen_stimulus.py", str(vectors)])
        print(generated.stdout, end="")
        require(generated.returncode == 0, "vector_generation")

        variants = [
            ("normal", [], 0, NORMAL_SUMMARY, "TEST_PASS"),
            ("fault", ["-DBUG_RELOAD_RACE"], 1, FAULT_SUMMARY, "TEST_FAIL"),
        ]
        for name, defines, expected_status, summary, marker in variants:
            image = temp / f"{name}.vvp"
            compile_args = [
                "iverilog", "-g2012", "-Wall", *defines,
                "-s", "tb_mod10_counter", "-o", str(image),
                "mod10_counter.sv", "tb_mod10_counter.sv",
            ]
            print(f"--- {name}: compile ---")
            compiled = run_command(compile_args)
            print(compiled.stdout, end="")
            require(compiled.returncode == 0, f"{name}_compile")

            simulated = run_command(["vvp", str(image), f"+VECTORS={vectors}"])
            (LOGS / f"{name}.log").write_text(simulated.stdout, encoding="utf-8")
            print(f"--- {name}: vvp raw output ---")
            print(simulated.stdout, end="")
            print(f"RAW_STATUS {name}={simulated.returncode}")
            require(simulated.returncode == expected_status, f"{name}_raw_status")
            require(summary in simulated.stdout.splitlines(), f"{name}_summary")
            require(marker in simulated.stdout.splitlines(), f"{name}_marker")
            if name == "fault":
                require(FAULT_DIAG in simulated.stdout.splitlines(), "fault_diagnostic")

    print("OUTER_MATCH normal_errors=0 fault_errors=9 target=1280 diagnostic=reload_race")
    print("REGRESSION_PASS normal_status=0 fault_status=1")


if __name__ == "__main__":
    main()
