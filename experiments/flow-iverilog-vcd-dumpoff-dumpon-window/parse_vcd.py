#!/usr/bin/env python3
"""Check dump windows and resumed values against testbench reference samples."""

import re
import sys
from pathlib import Path

WATCH = {"tb.dut.count", "tb.valid", "tb.ready", "tb.rst"}
REF_RE = re.compile(r"REF t=(\d+) count=(\d+) valid=([01]) ready=([01]) rst=([01])")
MARK_RE = re.compile(
    r"MARK (OFF|ON) id=(\d+) t=(\d+) count=(\d+) valid=([01]) ready=([01]) rst=([01])"
)


def parse_reference(text):
    refs = []
    marks = {}
    for line in text.splitlines():
        ref = REF_RE.search(line)
        if ref:
            t, count, valid, ready, rst = ref.groups()
            refs.append((int(t), {
                "tb.dut.count": format(int(count), "b"),
                "tb.valid": valid,
                "tb.ready": ready,
                "tb.rst": rst,
            }))
        mark = MARK_RE.search(line)
        if mark:
            kind, ident, t, count, valid, ready, rst = mark.groups()
            marks[(kind, int(ident))] = (int(t), {
                "tb.dut.count": format(int(count), "b"),
                "tb.valid": valid,
                "tb.ready": ready,
                "tb.rst": rst,
            })
    return refs, marks


def parse_vcd(text):
    scope = []
    code_to_name = {}
    times = set()
    snapshots = {}
    current_time = None
    block = None
    in_values = False

    for raw in text.splitlines():
        line = raw.strip()
        if line.startswith("$scope "):
            scope.append(line.split()[2])
        elif line.startswith("$upscope"):
            scope.pop()
        elif line.startswith("$var "):
            fields = line.split()
            code, name = fields[3], fields[4]
            full_name = ".".join(scope + [name])
            if full_name in WATCH:
                code_to_name[code] = full_name
        elif line.startswith("$enddefinitions"):
            in_values = True
        elif not in_values:
            continue
        elif line.startswith("#"):
            current_time = int(line[1:])
            times.add(current_time)
            block = None
        elif line in {"$dumpvars", "$dumpoff", "$dumpon", "$dumpall"}:
            block = line[1:]
            snapshots.setdefault(current_time, {}).setdefault(block, {})
        elif line == "$end":
            block = None
        elif current_time is not None:
            match = re.match(r"^b([01xzXZ]+)\s+(\S+)$", line)
            if match:
                value, code = match.groups()
            else:
                match = re.match(r"^([01xzXZ])(\S+)$", line)
                if not match:
                    continue
                value, code = match.groups()
            if code in code_to_name and block in {"dumpoff", "dumpon", "dumpall"}:
                snapshots[current_time][block][code_to_name[code]] = value.lower()
    return times, snapshots


def latest_reference(refs, timestamp):
    candidates = [state for t, state in refs if t <= timestamp]
    if not candidates:
        raise ValueError(f"no reference sample at or before {timestamp}ps")
    return candidates[-1]


def main():
    if len(sys.argv) != 3:
        print("usage: parse_vcd.py <window.vcd> <sim.log>", file=sys.stderr)
        return 2

    vcd_path, log_path = map(Path, sys.argv[1:])
    times, snapshots = parse_vcd(vcd_path.read_text())
    refs, marks = parse_reference(log_path.read_text())
    errors = []

    for ident in (1, 2, 3):
        try:
            off_time, off_mark = marks[("OFF", ident)]
            on_time, on_mark = marks[("ON", ident)]
            interior = sorted(t for t in times if off_time < t < on_time)
            actual = snapshots.get(on_time, {}).get("dumpon", {})
            expected = latest_reference(refs, on_time)
            if interior:
                errors.append(f"window {ident}: interior timestamps {interior}")
            if actual != expected:
                errors.append(f"window {ident}: resumed {actual} != reference {expected}")
            if on_mark != expected:
                errors.append(f"window {ident}: ON marker {on_mark} != reference {expected}")
            if "dumpoff" not in snapshots.get(off_time, {}):
                errors.append(f"window {ident}: missing dumpoff snapshot")
            count = int(expected["tb.dut.count"], 2)
            print(
                f"WINDOW {ident} off_ps={off_time} on_ps={on_time} "
                f"interior_samples={len(interior)} first_count={count} "
                f"first_valid={expected['tb.valid']} first_ready={expected['tb.ready']} "
                f"first_rst={expected['tb.rst']} off_count={int(off_mark['tb.dut.count'], 2)} "
                f"status={'MATCH' if not errors else 'CHECK'}"
            )
        except (KeyError, ValueError) as exc:
            errors.append(f"window {ident}: {exc}")

    print(f"VCD_SUMMARY timestamps={len(times)} watched_signals={len(WATCH)} windows=3")
    if errors:
        for error in errors:
            print(f"ERROR {error}")
        print("VCD_CHECK FAIL")
        return 1
    print("VCD_CHECK PASS all_windows_empty_inside all_resume_values_match")
    return 0


if __name__ == "__main__":
    sys.exit(main())
