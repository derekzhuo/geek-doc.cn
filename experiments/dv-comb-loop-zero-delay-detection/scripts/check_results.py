#!/usr/bin/env python3
"""Independent expected-result checks; do not infer PASS from simulator exit alone."""
import pathlib
import re
import sys

root = pathlib.Path(__file__).resolve().parents[1]
results = root / "results"


def lines(name):
    return (results / name).read_text().splitlines()


def require(condition, message):
    if not condition:
        print(f"CHECK_FAIL {message}")
        raise SystemExit(1)


zero_rc = (results / "zero.rc").read_text().strip()
require(zero_rc == "124", f"zero timeout exit expected 124, got {zero_rc}")
zero_log = (results / "zero.log").read_text()
require("ZERO_REACHED" not in zero_log, "zero-delay loop unexpectedly reached simulated t=10ns")

expected_cut = [
    "CUT_OK seed=0 a=1 b=0",
    "CUT_OK seed=1 a=0 b=1",
    "CUT_SUMMARY checks=2 status=PASS",
]
cut = [line for line in lines("cut.log") if line.startswith("CUT_")]
require(cut == expected_cut, f"cut-loop events differ: {cut}")

expected_delayed = [
    "DELAYED_OK time=6000 a=0 b=0",
    "DELAYED_OK time=11000 a=1 b=1",
    "DELAYED_OK time=15000 a=0 b=0",
    "DELAYED_OK time=20000 a=0 b=0",
    "DELAYED_SUMMARY checks=4 changes_while_enabled=2 status=PASS",
]
delayed = [line for line in lines("delayed.log") if line.startswith("DELAYED_")]
require(delayed == expected_delayed, f"delayed-loop events differ: {delayed}")

ring = [line for line in lines("gated_ring.log") if line.startswith("RING_")]
expected_ring_states = [
    "RING_OK time=6000 ring=101",
    "RING_OK time=23000 ring=101",
    "RING_OK time=29000 ring=101",
]
require(ring[:3] == expected_ring_states, f"gated-ring states differ: {ring[:3]}")
require(len(ring) == 4, f"gated-ring expected 3 states plus summary, got {len(ring)}")
match = re.fullmatch(
    r"RING_SUMMARY checks=3 enabled_transitions=(\d+) stable_after_disable=PASS status=PASS",
    ring[3],
)
require(match is not None, f"gated-ring summary malformed: {ring[3]}")
transitions = int(match.group(1))
require(transitions >= 2, f"gated ring did not oscillate: {transitions}")
print(f"EXPECTED_RING_OSCILLATION enabled_transitions={transitions} independent_minimum=2")

for name in ("cut", "delayed", "gated_ring"):
    require((results / f"{name}.rc").read_text().strip() == "0", f"{name} exit was not zero")
    require("MISMATCH" not in (results / f"{name}.log").read_text(), f"{name} contains MISMATCH")

yosys_zero = (results / "yosys-zero.log").read_text()
require("Found 1 SCCs in module loop_zero." in yosys_zero, "Yosys did not retain the zero-loop SCC")
yosys_post_proc = (results / "yosys-zero-post-proc.log").read_text()
require("Found 0 SCCs in module loop_zero." in yosys_post_proc, "Yosys post-proc boundary changed")
yosys_cut = (results / "yosys-cut.log").read_text()
require("Found 0 SCCs in module loop_cut." in yosys_cut, "cut-loop negative control still has an SCC")
verilator_zero = (results / "verilator-zero.log").read_text()
require("%Warning-UNOPTFLAT:" in verilator_zero, "Verilator UNOPTFLAT diagnostic missing")
verilator_cut = (results / "verilator-cut.log").read_text()
require("UNOPTFLAT" not in verilator_cut, "Verilator negative control unexpectedly has UNOPTFLAT")

for name in ("cut", "delayed", "gated_ring"):
    baseline = (results / f"{name}.log").read_bytes()
    recovery = (results / f"{name}-rerun.log").read_bytes()
    require(baseline == recovery, f"{name} recovery rerun differs from baseline")

print("EXPECTED_RESULTS_OK zero_rc=124 cut_checks=2 delayed_checks=4 ring_checks=3")
print("STATIC_CONTROLS_OK zero_scc=1 cut_scc=0 zero_unoptflat=1 cut_unoptflat=0")
print("RECOVERY_RERUN_IDENTICAL logs=3")
