#!/usr/bin/env python3
"""Recompute expected PTE-flag fault outcomes from the raw QEMU transcript."""

import argparse
import json
import re
import sys
from pathlib import Path

MAGIC = 0x5A5A5A5A5A5A5A5A
REWRITE = 0x1111111111111111
TRAPFRAME = 0x3FFFFFE000

# Expected outcomes derived from kernel/trap.c and kernel/vm.c, not from log markers.
EXPECTED = [
    {
        "name": "baseline",
        "op": 0,
        "store": False,
        "scause": None,
        "parent_status": 0,
        "after": MAGIC,
        "reason": "PTE_U|PTE_W|PTE_V intact; load returns the written magic",
    },
    {
        "name": "clear-U-load",
        "op": 1,
        "store": False,
        "scause": 0xD,
        "parent_status": -1,
        "after": None,
        "reason": "PTE_U cleared, load page fault, ismapped() true, usertrap kills process",
    },
    {
        "name": "clear-W-store",
        "op": 2,
        "store": True,
        "scause": 0xF,
        "parent_status": -1,
        "after": None,
        "reason": "PTE_W cleared, store page fault, ismapped() true, usertrap kills process",
    },
    {
        "name": "clear-V-load",
        "op": 3,
        "store": False,
        "scause": None,
        "parent_status": 0,
        "after": 0,
        "reason": "PTE_V cleared, load page fault, ismapped() false, vmfault installs a zero page",
    },
    {
        "name": "clear-U-store",
        "op": 1,
        "store": True,
        "scause": 0xF,
        "parent_status": -1,
        "after": None,
        "reason": "PTE_U cleared, store page fault, ismapped() true, usertrap kills process",
    },
]

BEGIN = re.compile(r"^XO018 BEGIN name=(\S+)$")
PARENT = re.compile(r"^XO018 PARENT name=(\S+) child=(\d+) status=(-?\d+)$")
BASE = re.compile(r"^XO018 SCENARIO=(\S+) STEP=base va=0x([0-9a-fA-F]+) before=0x([0-9a-fA-F]+)$")
CLEAR = re.compile(r"^XO018 SCENARIO=(\S+) STEP=clear op=(\d+) rc=(-?\d+)$")
ACCESS = re.compile(
    r"^XO018 SCENARIO=(\S+) STEP=access kind=(\S+) after=0x([0-9a-fA-F]+)$"
)
UPTRAP = re.compile(r"^usertrap\(\): unexpected scause 0x([0-9a-fA-F]+) pid=(\d+)$", re.MULTILINE)
SEPC_STVAL = re.compile(r"^\s*sepc=0x([0-9a-fA-F]+) stval=0x([0-9a-fA-F]+)$")


def parse_segments(lines):
    segments = []
    current = None
    for idx, line in enumerate(lines):
        m = BEGIN.match(line)
        if m:
            current = {"name": m.group(1), "begin_line": idx + 1, "lines": []}
            segments.append(current)
            continue
        if current is None:
            continue
        current["lines"].append((idx + 1, line))
        m = PARENT.match(line)
        if m:
            current["parent_line"] = idx + 1
            current = None
    return segments


def verify(text):
    errors = []
    lines = text.split("\n")
    parsed = []
    segments = parse_segments(lines)

    if len(segments) != len(EXPECTED):
        errors.append(
            f"scenario count {len(segments)} != expected {len(EXPECTED)}"
        )

    for i, seg in enumerate(segments):
        spec = EXPECTED[i] if i < len(EXPECTED) else None
        entry = {
            "name": seg["name"],
            "begin_line": seg["begin_line"],
            "parent_line": seg.get("parent_line"),
            "expected": spec,
        }
        if spec is None:
            errors.append(f"segment {i}: unexpected scenario {seg['name']}")
            parsed.append(entry)
            continue
        if seg["name"] != spec["name"]:
            errors.append(
                f"segment {i}: order mismatch {seg['name']} != {spec['name']}"
            )
        if "parent_line" not in seg:
            errors.append(f"{spec['name']}: missing PARENT line")
            parsed.append(entry)
            continue

        base_m = clear_m = access_m = parent_m = None
        traps = []
        for lineno, line in seg["lines"]:
            m = BASE.match(line)
            if m:
                base_m = (lineno, m)
                continue
            m = CLEAR.match(line)
            if m:
                clear_m = (lineno, m)
                continue
            m = ACCESS.match(line)
            if m:
                access_m = (lineno, m)
                continue
            m = PARENT.match(line)
            if m:
                parent_m = (lineno, m)
                continue
            m = UPTRAP.match(line)
            if m:
                scause = int(m.group(1), 16)
                pid = int(m.group(2))
                stval = None
                for next_lineno, next_line in seg["lines"]:
                    if next_lineno == lineno + 1:
                        sm = SEPC_STVAL.match(next_line)
                        if sm:
                            stval = int(sm.group(2), 16)
                        break
                traps.append(
                    {
                        "line": lineno,
                        "scause": scause,
                        "pid": pid,
                        "stval": stval,
                    }
                )

        if base_m is None:
            errors.append(f"{spec['name']}: missing STEP=base line")
            parsed.append(entry)
            continue
        _, bm = base_m
        if bm.group(1) != spec["name"]:
            errors.append(f"{spec['name']}: base marker name mismatch")
        va = int(bm.group(2), 16)
        before = int(bm.group(3), 16)
        entry["va"] = f"0x{va:x}"
        entry["before"] = f"0x{before:x}"
        if va % 4096 != 0 or va == 0 or va >= TRAPFRAME:
            errors.append(f"{spec['name']}: invalid page-aligned user VA 0x{va:x}")
        if before != MAGIC:
            errors.append(
                f"{spec['name']}: baseline magic {hex(before)} != {hex(MAGIC)}"
            )

        _, pm = parent_m
        child_pid = int(pm.group(2))
        status = int(pm.group(3))
        entry["child_pid"] = child_pid
        entry["parent_status"] = status
        if pm.group(1) != spec["name"]:
            errors.append(f"{spec['name']}: PARENT marker name mismatch")
        if status != spec["parent_status"]:
            errors.append(
                f"{spec['name']}: wait status {status} != expected {spec['parent_status']}"
            )

        if spec["op"] == 0:
            if clear_m is not None:
                errors.append(f"{spec['name']}: baseline must not clear a bit")
        else:
            if clear_m is None:
                errors.append(f"{spec['name']}: missing STEP=clear line")
            else:
                _, cm = clear_m
                op, rc = int(cm.group(2)), int(cm.group(3))
                entry["clear_op"] = op
                entry["clear_rc"] = rc
                if op != spec["op"] or rc != 0:
                    errors.append(
                        f"{spec['name']}: clear op={op} rc={rc} != expected op={spec['op']} rc=0"
                    )

        entry["traps"] = traps
        expected_scause = spec["scause"]
        if expected_scause is None:
            if traps:
                errors.append(
                    f"{spec['name']}: unexpected scause present: {traps}"
                )
            if access_m is None:
                errors.append(f"{spec['name']}: missing STEP=access line")
            else:
                _, am = access_m
                kind, after = am.group(2), int(am.group(3), 16)
                entry["after"] = f"0x{after:x}"
                entry["access_kind"] = kind
                want_kind = "store+load" if spec["store"] else "load"
                if kind != want_kind:
                    errors.append(
                        f"{spec['name']}: access kind {kind} != {want_kind}"
                    )
                if after != spec["after"]:
                    errors.append(
                        f"{spec['name']}: after {hex(after)} != expected {hex(spec['after'])}"
                    )
        else:
            if access_m is not None:
                errors.append(
                    f"{spec['name']}: STEP=access should not appear on a killed child"
                )
            if len(traps) != 1:
                errors.append(
                    f"{spec['name']}: expected exactly 1 unexpected scause, got {len(traps)}"
                )
            else:
                t = traps[0]
                if t["scause"] != expected_scause:
                    errors.append(
                        f"{spec['name']}: scause {hex(t['scause'])} != expected {hex(expected_scause)}"
                    )
                if t["pid"] != child_pid:
                    errors.append(
                        f"{spec['name']}: trap pid {t['pid']} != child {child_pid}"
                    )
                if t["stval"] != va:
                    errors.append(
                        f"{spec['name']}: stval {None if t['stval'] is None else hex(t['stval'])} != va {hex(va)}"
                    )
                entry["observed_scause"] = f"0x{t['scause']:x}"
                entry["stval"] = None if t["stval"] is None else f"0x{t['stval']:x}"

        parsed.append(entry)

    if "xv6 kernel panic" in text:
        errors.append("kernel panic observed in transcript")
    if "XO018 ALL_SCENARIOS_DONE" not in text:
        errors.append("missing XO018 ALL_SCENARIOS_DONE")

    all_traps = UPTRAP.findall(text)
    if len(all_traps) != 3:
        errors.append(f"total unexpected scause lines {len(all_traps)} != 3")
    all_scauses = sorted(int(t[0], 16) for t in all_traps)
    if all_scauses != [0xD, 0xF, 0xF]:
        errors.append(
            "scause multiset " + str([hex(x) for x in all_scauses]) + " != [0xd, 0xf, 0xf]"
        )

    return parsed, errors


def main():
    ap = argparse.ArgumentParser()
    ap.add_argument("--results", default="results/local-1")
    args = ap.parse_args()
    results = Path(args.results)
    log_path = results / "run1.log"
    if not log_path.is_file():
        print(f"missing {log_path}", file=sys.stderr)
        return 2

    text = log_path.read_text(encoding="utf-8")
    parsed, errors = verify(text)
    (results / "parsed-results.json").write_text(
        json.dumps({"log": "run1.log", "scenarios": parsed}, ensure_ascii=False, indent=2)
        + "\n",
        encoding="utf-8",
    )
    summary = {
        "log": str(log_path.name),
        "log_lines": len(text.splitlines()),
        "scenarios_checked": len(parsed),
        "unexpected_scause_count": len(UPTRAP.findall(text)),
        "errors": errors,
        "result": "PASS" if not errors else "FAIL",
    }
    (results / "verified-summary.json").write_text(
        json.dumps(summary, ensure_ascii=False, indent=2) + "\n",
        encoding="utf-8",
    )
    for e in errors:
        print("FAIL:", e)
    print(
        f"[xo018] verify {summary['result']} scenarios={summary['scenarios_checked']} "
        f"unexpected_scause={summary['unexpected_scause_count']} errors={len(errors)}"
    )
    return 0 if not errors else 1


if __name__ == "__main__":
    raise SystemExit(main())
