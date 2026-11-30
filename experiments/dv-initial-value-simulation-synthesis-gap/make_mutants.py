#!/usr/bin/env python3
"""Create two single-edit semantic mutants from the checked-in RTL."""

import pathlib

ROOT = pathlib.Path(__file__).resolve().parent
BUILD = ROOT / "build"

initial_source = (ROOT / "initial_value.sv").read_text(encoding="utf-8")
old_initial = "initial q = 1'b1;"
assert initial_source.count(old_initial) == 1
(BUILD / "mutant_initial.sv").write_text(
    initial_source.replace(old_initial, "initial q = 1'b0;"), encoding="utf-8")

reset_source = (ROOT / "reset_value.sv").read_text(encoding="utf-8")
old_reset = "q <= 1'b0;"
assert reset_source.count(old_reset) == 1
(BUILD / "mutant_reset.sv").write_text(
    reset_source.replace(old_reset, "q <= 1'b1;"), encoding="utf-8")
print("MUTANTS_CREATED initial_one_to_zero reset_zero_to_one")
