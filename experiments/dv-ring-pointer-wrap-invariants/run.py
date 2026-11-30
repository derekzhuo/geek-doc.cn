#!/usr/bin/env python3
"""Generate expectations from inputs only, then run simulation and Yosys proofs."""

from pathlib import Path
import shutil
import subprocess
import sys

ROOT = Path(__file__).resolve().parent
BUILD = ROOT / "build"
DEPTH = 10
MASK = 31


def controls(cycle):
    if cycle == 0:
        return 0, 1, 1
    return 1, 1, int(cycle >= 4 and cycle % 4 != 0)


def step(state, rst_n, wr_en, rd_en):
    wr_ptr, wr_seq, rd_ptr, rd_seq = state
    if not rst_n:
        return 0, 0, 0, 0
    if wr_en:
        wr_ptr = 0 if wr_ptr == DEPTH - 1 else wr_ptr + 1
        wr_seq = (wr_seq + 1) & MASK
    if rd_en:
        rd_ptr = 0 if rd_ptr == DEPTH - 1 else rd_ptr + 1
        rd_seq = (rd_seq + 1) & MASK
    return wr_ptr, wr_seq, rd_ptr, rd_seq


def generate_vectors():
    BUILD.mkdir(exist_ok=True)
    state = (0, 0, 0, 0)
    rows = []
    for cycle in range(73):
        rst_n, wr_en, rd_en = controls(cycle)
        state = step(state, rst_n, wr_en, rd_en)
        rows.append((cycle, rst_n, wr_en, rd_en, *state))
    (BUILD / "vectors.txt").write_text(
        "".join(" ".join(map(str, row)) + "\n" for row in rows),
        encoding="ascii",
    )


def execute(command, expected=0):
    print("+ " + " ".join(command), flush=True)
    result = subprocess.run(
        command, cwd=ROOT, text=True, stdout=subprocess.PIPE,
        stderr=subprocess.STDOUT, check=False
    )
    print(result.stdout, end="", flush=True)
    print(f"RAW_EXIT status={result.returncode}", flush=True)
    if expected is not None and result.returncode != expected:
        raise RuntimeError(f"unexpected exit {result.returncode}, expected {expected}")
    return result


def main():
    print("python3 run.py", flush=True)
    if shutil.which("iverilog") is None or shutil.which("yosys") is None:
        raise RuntimeError("iverilog and yosys are required")
    generate_vectors()
    sources = ["ring_pair.sv", "tb_ring_pair.sv"]

    execute(["iverilog", "-g2012", "-s", "tb_ring_pair", "-o",
             "build/normal.vvp", *sources])
    normal = execute(["vvp", "build/normal.vvp"], expected=0)
    normal_line = ("TEST_PASS checks=73 errors=0 write_wraps=7 read_wraps=5 "
                   "write_seq_wraps=2 read_seq_wraps=1")
    if normal_line not in normal.stdout.splitlines():
        raise RuntimeError("normal coverage signature changed")

    formal_sources = "ring_pair.sv formal_ring_pair.sv"
    common = ("read_verilog -formal -sv " + formal_sources +
              "; prep -top formal_ring_pair -flatten; async2sync; chformal -lower; ")
    print("FORMAL_BMC depth=40 reset=zero-state inputs=unconstrained", flush=True)
    bmc = execute(["yosys", "-p", common +
                   "sat -verify -prove-asserts -seq 40 -set-init-zero -set-def-inputs"],
                  expected=0)
    if "SAT proof finished - no model found: SUCCESS!" not in bmc.stdout:
        raise RuntimeError("bounded proof success marker missing")

    print("FORMAL_TEMPINDUCT reset=zero-state inputs=unconstrained", flush=True)
    induct = execute(["yosys", "-p", common +
                      "sat -verify -prove-asserts -tempinduct -set-init-zero -set-def-inputs"],
                     expected=0)
    if "Induction step proven: SUCCESS!" not in induct.stdout:
        raise RuntimeError("induction success marker missing")

    execute(["iverilog", "-g2012", "-DBUG_PTR_RANGE", "-s", "tb_ring_pair",
             "-o", "build/fault.vvp", *sources])
    fault = execute(["vvp", "build/fault.vvp"], expected=1)
    expected_diag = ("DIAG pointer_range cycle=10 expected_wr_ptr=0 actual_wr_ptr=10 "
                     "expected_wr_seq=10 actual_wr_seq=10")
    expected_summary = "TEST_FAIL checks=73 errors=63 first_cycle=10"
    lines = fault.stdout.splitlines()
    if expected_diag not in lines or expected_summary not in lines:
        raise RuntimeError("fault did not produce the exact expected counterexample")

    print("FORMAL_FAULT_EXPECTED property=wr_ptr_range", flush=True)
    fault_common = ("read_verilog -formal -sv -DBUG_PTR_RANGE " + formal_sources +
                    "; prep -top formal_ring_pair -flatten; async2sync; chformal -lower; ")
    formal_fault = execute(["yosys", "-p", fault_common +
                            "sat -prove-asserts -seq 16 -set-init-zero -set-def-inputs"],
                           expected=0)
    if "SAT proof finished - model found: FAIL!" not in formal_fault.stdout:
        raise RuntimeError("formal fault lacks a concrete counterexample")

    print("EXPECTED_FAULT_PASS raw_vvp_exit=1 first_cycle=10 errors=63 "
          f"formal_status={formal_fault.returncode}", flush=True)
    print("REGRESSION_PASS normal_status=0 formal_bmc=PASS "
          "formal_induction=PASS fault_status=1", flush=True)


if __name__ == "__main__":
    try:
        main()
    except Exception as exc:
        print(f"REGRESSION_ERROR {exc}", file=sys.stderr)
        sys.exit(2)
