#!/usr/bin/env python3
"""Recompute every cycle from reset/input history; RESULT lines are only cross-checks."""

import argparse
import re
import shutil
import sys
import tempfile
from pathlib import Path

EXPECTED = {
    "full": {"exit": 0, "errors": 0, "outputs": 4},
    "partial_good": {"exit": 0, "errors": 0, "outputs": 4},
    "keep_valid": {"exit": 2, "error_cycles": {3, 4, 13, 14}},
    "stale_requeue": {"exit": 2, "error_cycles": {5, 10}},
}
SAMPLE_RE = re.compile(
    r"SAMPLE variant=(\w+) cycle=(\d+) rst_n=([01]) in_valid=([01]) "
    r"in_data=0x([0-9A-Fa-f]{2}) out_valid=([01]) out_data=0x([0-9A-Fa-f]{2}) "
    r"expected_valid=[01] expected_data=(?:none|0x[0-9A-Fa-f]{2}) verdict=(PASS|FAIL)"
)
RESULT_RE = re.compile(
    r"RESULT variant=(\w+) cycles=(\d+) resets=(\d+) driven=(\d+) "
    r"outputs=(\d+) legal_holds=(\d+) errors=(\d+)"
)


class AuditError(Exception):
    pass


def require(condition, message):
    if not condition:
        raise AuditError(message)


def audit_one(directory, variant):
    path = directory / f"{variant}.log"
    require(path.is_file(), f"missing log: {variant}")
    text = path.read_text(encoding="utf-8")
    require(text.strip(), f"empty log: {variant}")
    lines = text.splitlines()
    require(len(lines) >= 20, f"truncated log: {variant}")
    samples = []
    for line in lines:
        match = SAMPLE_RE.search(line)
        if match:
            v, c, rst, iv, idata, ov, odata, logged_verdict = match.groups()
            require(v == variant, f"stale/foreign log in {variant}: sample variant={v}")
            samples.append({
                "cycle": int(c), "rst": int(rst), "iv": int(iv),
                "idata": int(idata, 16), "ov": int(ov),
                "odata": int(odata, 16), "logged_verdict": logged_verdict,
            })
    require(len(samples) == 17, f"{variant}: expected 17 samples, got {len(samples)}")
    require([s["cycle"] for s in samples] == list(range(17)), f"{variant}: cycle gap/reuse")

    errors = set()
    outputs = 0
    legal_holds = 0
    previous_data = None
    for s in samples:
        expected_valid = bool(s["rst"] and s["iv"])
        bad = s["ov"] != int(expected_valid)
        if expected_valid and s["ov"] and s["odata"] != s["idata"]:
            bad = True
        if variant == "full" and not s["rst"] and s["odata"] != 0:
            bad = True
        if bad:
            errors.add(s["cycle"])
        require((s["logged_verdict"] == "FAIL") == bad,
                f"{variant}: logged verdict disagrees at cycle {s['cycle']}")
        outputs += s["ov"]
        if not s["ov"] and previous_data is not None and s["odata"] == previous_data:
            legal_holds += 1
        previous_data = s["odata"]

    results = [m.groups() for line in lines if (m := RESULT_RE.search(line))]
    require(len(results) == 1, f"{variant}: missing/duplicated result")
    rv, cycles, resets, driven, result_outputs, result_holds, result_errors = results[0]
    require(rv == variant, f"{variant}: wrong result variant")
    require((int(cycles), int(resets), int(driven)) == (17, 4, 4),
            f"{variant}: wrong structural counts")
    require(int(result_outputs) == outputs, f"{variant}: fabricated output counter")
    require(int(result_holds) == legal_holds, f"{variant}: fabricated hold counter")
    require(int(result_errors) == len(errors), f"{variant}: fabricated error counter")

    exit_lines = [line for line in lines if line.startswith("RAW_SIM_EXIT")]
    require(not exit_lines, f"{variant}: unexpected embedded exit record")
    expect = EXPECTED[variant]
    if "error_cycles" in expect:
        require(errors == expect["error_cycles"],
                f"{variant}: semantic mutant not caught at required cycles: {sorted(errors)}")
    else:
        require(not errors, f"{variant}: unexpected errors at {sorted(errors)}")
        require(outputs == expect["outputs"], f"{variant}: missing valid transactions")
    if variant == "partial_good":
        require(legal_holds >= 5, "partial_good: retained idle payload was not exercised")
        by_cycle = {s["cycle"]: s for s in samples}
        require(by_cycle[3]["odata"] == 0x11 and by_cycle[3]["ov"] == 0,
                "partial_good: valid=0 with retained 0x11 must be legal")
    return {"errors": len(errors), "outputs": outputs, "holds": legal_holds}


def audit_all(directory, combined=False):
    summaries = {}
    for variant in EXPECTED:
        summaries[variant] = audit_one(directory, variant)
    text = (directory / "raw-exits.log").read_text(encoding="utf-8")
    for variant, expect in EXPECTED.items():
        token = f"RAW_SIM_EXIT variant={variant} exit={expect['exit']}"
        require(text.count(token) == 1, f"missing/wrong raw exit: {variant}")
    return summaries


def self_test(source):
    with tempfile.TemporaryDirectory(prefix="reset-audit-negative-") as tmp:
        root = Path(tmp)
        cases = ["empty", "missing", "fake_counter", "stale_reuse"]
        for case in cases:
            directory = root / case
            shutil.copytree(source, directory)
            if case == "empty":
                (directory / "keep_valid.log").write_text("", encoding="utf-8")
            elif case == "missing":
                (directory / "stale_requeue.log").unlink()
            elif case == "fake_counter":
                path = directory / "keep_valid.log"
                text = path.read_text(encoding="utf-8")
                text = text.replace("RESULT variant=keep_valid cycles=17 resets=4 driven=4 outputs=8 legal_holds=8 errors=4",
                                    "RESULT variant=keep_valid cycles=17 resets=4 driven=4 outputs=8 legal_holds=8 errors=0")
                require(text != path.read_text(encoding="utf-8"), "self-test setup failed")
                path.write_text(text, encoding="utf-8")
            elif case == "stale_reuse":
                shutil.copyfile(directory / "full.log", directory / "keep_valid.log")
            try:
                audit_all(directory)
            except AuditError as exc:
                print(f"NEG_CHECK name={case} verdict=REJECT reason={exc}")
            else:
                raise AuditError(f"negative case accepted: {case}")
        # Both independent semantic mutations must be rejected by recomputation.
        for mutant in ("keep_valid", "stale_requeue"):
            directory = root / f"accept_{mutant}"
            shutil.copytree(source, directory)
            shutil.copyfile(directory / "full.log", directory / f"{mutant}.log")
            try:
                audit_all(directory)
            except AuditError as exc:
                print(f"NEG_CHECK name={mutant}_removed verdict=REJECT reason={exc}")
            else:
                raise AuditError(f"semantic mutation escaped: {mutant}")


def main():
    parser = argparse.ArgumentParser()
    parser.add_argument("directory", type=Path)
    parser.add_argument("--self-test", action="store_true")
    parser.add_argument("--combined", action="store_true")
    args = parser.parse_args()
    try:
        summaries = audit_all(args.directory, args.combined)
        for variant, summary in summaries.items():
            print(f"AUDIT variant={variant} outputs={summary['outputs']} "
                  f"legal_holds={summary['holds']} errors={summary['errors']} verdict=CONFIRMED")
        if args.self_test:
            self_test(args.directory)
            print("NEGATIVE_AUDIT cases=6 rejected=6")
    except (AuditError, OSError) as exc:
        print(f"AUDIT_REJECT {exc}")
        return 1
    return 0


if __name__ == "__main__":
    sys.exit(main())
