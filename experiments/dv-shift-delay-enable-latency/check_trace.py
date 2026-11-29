#!/usr/bin/env python3
"""Independent transaction-age reference; consumes interface traces only."""

import re
import sys

N = 4
TRACE_RE = re.compile(r"^TRACE (.*)$")


def parse_trace(path):
    rows = []
    with open(path, encoding="ascii") as stream:
        for line in stream:
            match = TRACE_RE.match(line.strip())
            if match:
                row = {}
                for item in match.group(1).split():
                    key, value = item.split("=", 1)
                    row[key] = int(value)
                rows.append(row)
    return rows


def main():
    if len(sys.argv) != 3:
        raise SystemExit("usage: check_trace.py TRACE_LOG LABEL")
    rows = parse_trace(sys.argv[1])
    label = sys.argv[2]
    if len(rows) != 44:
        print(f"CHECK_FATAL trace={label} cycles={len(rows)} expected_cycles=44")
        return 2
    valid = [False] * N
    seqs = [0] * N
    births = [0] * N
    birth_en = [0] * N
    accepted_birth_en = {}
    enable_tick = 0
    errors = 0
    checks = 0
    first_diag = None
    expected_order = []
    actual_order = []
    output_events = 0
    max_wall_age = 0
    max_enable_age = 0

    for row in rows:
        cycle = row["cycle"]
        expected_valid = False
        expected_seq = 0
        expected_birth = 0
        expected_wall_age = 0
        expected_enable_age = 0

        if not row["rst_n"]:
            valid = [False] * N
            seqs = [0] * N
            births = [0] * N
            birth_en = [0] * N
            accepted_birth_en = {}
            enable_tick = 0
        elif row["bypass"]:
            valid = [False] * N
            seqs = [0] * N
            births = [0] * N
            birth_en = [0] * N
            expected_valid = True
            expected_seq = row["in_seq"]
            expected_birth = row["in_birth"]
            expected_order.append(expected_seq)
        else:
            if row["en"]:
                enable_tick += 1
                for index in range(N - 1, 0, -1):
                    valid[index] = valid[index - 1]
                    seqs[index] = seqs[index - 1]
                    births[index] = births[index - 1]
                    birth_en[index] = birth_en[index - 1]
                valid[0] = True
                seqs[0] = row["in_seq"]
                births[0] = row["in_birth"]
                birth_en[0] = enable_tick
                accepted_birth_en[row["in_birth"]] = enable_tick
            expected_valid = valid[N - 1]
            expected_seq = seqs[N - 1] if expected_valid else 0
            expected_birth = births[N - 1] if expected_valid else 0
            if expected_valid:
                expected_wall_age = cycle - expected_birth
                expected_enable_age = enable_tick - birth_en[N - 1] + 1
            if row["en"] and expected_valid:
                expected_order.append(expected_seq)

        if row["bypass"] or (row["en"] and row["out_valid"]):
            actual_order.append(row["out_seq"])

        actual_value = (row["out_valid"], row["out_seq"], row["out_birth"])
        expected_value = (expected_valid, expected_seq, expected_birth)
        checks += 1
        if actual_value != expected_value:
            errors += 1
            if first_diag is None:
                first_diag = (cycle, expected_seq, row["out_seq"])
            print(f"MISMATCH cycle={cycle} kind=value expected={expected_value} actual={actual_value}")

        actual_wall_age = cycle - row["out_birth"] if row["out_valid"] else 0
        checks += 1
        if actual_wall_age != expected_wall_age:
            errors += 1
            print(f"MISMATCH cycle={cycle} kind=wall_age expected={expected_wall_age} actual={actual_wall_age}")

        actual_enable_age = 0
        if row["out_valid"] and not row["bypass"]:
            actual_enable_age = enable_tick - accepted_birth_en.get(row["out_birth"], enable_tick) + 1
        checks += 1
        if actual_enable_age != expected_enable_age:
            errors += 1
            print(f"MISMATCH cycle={cycle} kind=enable_age expected={expected_enable_age} actual={actual_enable_age}")
        if row["out_valid"]:
            output_events += 1
            max_wall_age = max(max_wall_age, actual_wall_age)
            if not row["bypass"]:
                max_enable_age = max(max_enable_age, actual_enable_age)
            print(f"AGE cycle={cycle} seq={row['out_seq']} wall_age={actual_wall_age} enable_age={actual_enable_age}")

    checks += 1
    if actual_order != expected_order:
        errors += 1
        print(f"MISMATCH kind=order expected={expected_order} actual={actual_order}")

    if first_diag is not None:
        print("DIAG first_cycle=%d expected_seq=%d actual_seq=%d" % first_diag)
    print(f"CHECK_SUMMARY trace={label} cycles={len(rows)} checks={checks} errors={errors} output_cycles={output_events} max_wall_age={max_wall_age} max_enable_age={max_enable_age}")
    if errors:
        print(f"CHECK_FAIL trace={label}")
        return 1
    print(f"CHECK_PASS trace={label}")
    return 0


if __name__ == "__main__":
    raise SystemExit(main())
