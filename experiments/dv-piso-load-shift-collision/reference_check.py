#!/usr/bin/env python3
"""Independent cycle reference: consumes only interface vectors and own history."""
import argparse
import csv
from collections import Counter
from pathlib import Path


def reference(vectors):
    active = False
    index = 0
    current_bit = 0
    expected = []
    sent = []
    active_frame = None
    frame_id = 0
    for row in vectors:
        cycle = row["cycle"]
        if not row["rst_n"]:
            active = False
            index = 0
            current_bit = 0
            active_frame = None
        elif row["load"]:
            active = True
            index = 0
            current_bit = (row["data"] >> 7) & 1
            frame_id += 1
            active_frame = {
                "id": frame_id,
                "data": row["data"],
                "first": cycle,
                "bits": [(cycle, current_bit)],
                "last": None,
            }
            sent.append(active_frame)
        elif row["shift"] and active:
            if index < 7:
                index += 1
                current_bit = (active_frame["data"] >> (7 - index)) & 1
                active_frame["bits"].append((cycle, current_bit))
                if index == 7:
                    active_frame["last"] = cycle
            else:
                active = False
                active_frame = None
        expected.append((current_bit, int(active)))
    return expected, sent


def parse_vectors(path):
    vectors = []
    for line in Path(path).read_text(encoding="ascii").splitlines():
        if not line.strip():
            continue
        cycle, label, rst_n, load, shift, data = line.split()
        vectors.append({
            "cycle": int(cycle), "label": label, "rst_n": int(rst_n),
            "load": int(load), "shift": int(shift), "data": int(data, 16),
        })
    return vectors


def parse_trace(path):
    trace = {}
    with Path(path).open(encoding="ascii", newline="") as handle:
        for row in csv.reader(handle):
            if row and row[0] == "TRACE":
                trace[int(row[1])] = {
                    "label": row[2], "rst_n": int(row[3]), "load": int(row[4]),
                    "shift": int(row[5]), "data": int(row[6], 16),
                    "bit": int(row[7]), "valid": int(row[8]),
                }
    return trace


def audit_reference(vectors, sent):
    assert vectors[0]["rst_n"] == 0
    assert len(vectors) == 297, len(vectors)
    matrix = [v for v in vectors if v["label"].startswith("matrix_") and
              "_load" not in v["label"] and "_advance" not in v["label"] and
              "_reset" not in v["label"] and "_release" not in v["label"]]
    assert len(matrix) == 32, len(matrix)
    keys = set()
    for row in matrix:
        parts = row["label"].split("_")
        keys.add((int(parts[1][1:]), int(parts[2][1]), int(parts[2][3])))
    assert keys == {(i, l, s) for i in range(8) for l in range(2) for s in range(2)}
    # Frames replaced before completion are intentionally absent from completed.
    completed = [f for f in sent if f["last"] is not None and f["last"] != f["first"] and f["data"] in (0xA6, 0x81, 0xF0, 0x3C)]
    assert [(f["data"], f["first"], f["last"]) for f in completed] == [
        (0xA6, 251, 259), (0x81, 263, 270),
        (0xF0, 275, 282), (0x3C, 283, 290),
    ]
    return Counter(v["label"].split("_")[0] for v in vectors)


def main():
    parser = argparse.ArgumentParser()
    parser.add_argument("--vectors", required=True)
    parser.add_argument("--trace", required=True)
    parser.add_argument("--side", choices=("good", "fault"), required=True)
    args = parser.parse_args()
    vectors = parse_vectors(args.vectors)
    expected, sent = reference(vectors)
    audit_reference(vectors, sent)
    if args.side == "fault":
        # Fault trace columns are converted to the same observable shape here.
        raw = []
        with Path(args.trace).open(encoding="ascii", newline="") as handle:
            for row in csv.reader(handle):
                if row and row[0] == "TRACE":
                    raw.append({
                        "cycle": int(row[1]), "label": row[2], "rst_n": int(row[3]),
                        "load": int(row[4]), "shift": int(row[5]), "data": int(row[6], 16),
                        "bit": int(row[9]), "valid": int(row[10]),
                    })
        trace = {r["cycle"]: r for r in raw}
    else:
        trace = parse_trace(args.trace)
    mismatches = []
    for row, (exp_bit, exp_valid) in zip(vectors, expected):
        actual = trace.get(row["cycle"])
        if actual is None:
            mismatches.append((row["cycle"], row["label"], "missing", exp_bit, exp_valid, "none", "none"))
            continue
        for field in ("label", "rst_n", "load", "shift", "data"):
            if actual[field] != row[field]:
                raise SystemExit(f"TRACE_INPUT_ERROR cycle={row['cycle']} field={field}")
        if (actual["bit"], actual["valid"]) != (exp_bit, exp_valid):
            mismatches.append((row["cycle"], row["label"], "value", exp_bit, exp_valid,
                               actual["bit"], actual["valid"]))
    extra = sorted(set(trace) - {v["cycle"] for v in vectors})
    for cycle in extra:
        mismatches.append((cycle, "unknown", "extra", "none", "none", "none", "none"))
    for cycle, label, kind, eb, ev, ab, av in mismatches:
        print(f"MISMATCH side={args.side} cycle={cycle} label={label} kind={kind} "
              f"expected=bit{eb}/valid{ev} actual=bit{ab}/valid{av}")
    completed = [f for f in sent if f["last"] is not None and f["last"] != f["first"] and f["data"] in (0xA6, 0x81, 0xF0, 0x3C)]
    print(f"REFERENCE side={args.side} cycles={len(vectors)} matrix_cases=32 completed_frames={len(completed)}")
    for frame in completed:
        print(f"FRAME side={args.side} id={frame['id']} data={frame['data']:02x} "
              f"first_cycle={frame['first']} last_cycle={frame['last']} bits={len(frame['bits'])}")
    print(f"CHECK side={args.side} checks={len(vectors) * 2} errors={len(mismatches)}")
    print(f"RESULT {'FAIL' if mismatches else 'PASS'} side={args.side} errors={len(mismatches)}")
    return 1 if mismatches else 0


if __name__ == "__main__":
    raise SystemExit(main())
