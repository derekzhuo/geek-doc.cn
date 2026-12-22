#!/usr/bin/env python3
"""Recompute the expected physical-page ledger from xv6 fork/sbrk semantics."""

import argparse
import csv
import json
import re
import sys
from pathlib import Path

PGSIZE = 4096
PHYSTOP = 0x88000000
NPROC = 64
EXPECTED_COMMIT = "fa2ddcb7ca87a77af579380a6eafd5aff163b44f"
EXPECTED_IMAGE = "sha256:2dd97e02e93d44e8f4e877671b38523c827bc2544dade2564ddb40561ece521c"

# Derived from kernel/proc.c, kernel/vm.c and Sv39 at the fixed commit:
# allocproc() -> 1 trapframe page
# proc_pagetable() -> 1 root page; mappages(TRAMPOLINE/TRAPFRAME) -> 1 L1 + 1 L0
# uvmcopy() -> 1 L1 + 1 L0 for low user VAs (<2 MiB), plus one data page
#              for every PTE_V page of the parent (U).
# The root page is shared, so 1 + (1+1) + (1+1) = 6 fixed pages per child.
FORK_FIXED_OVERHEAD = 6
BASE_NPROC = 3  # init, sh, and the test process itself

RE_BOOT = re.compile(
    r"^XO020 BOOT end=0x([0-9a-fA-F]+) phystop=0x([0-9a-fA-F]+) boot_free=(\d+)$"
)
RE_ROW = re.compile(
    r"^XO020 (BASE|HEAP|FORKBASE|TIER|LIMIT) level=(\d+) free=(\d+) "
    r"allocated=(\d+) nproc=(\d+) user_pages=(\d+) sz=(\d+)$"
)
RE_STOP = re.compile(
    r"^XO020 LIMIT_STOP children=(\d+) free=(\d+) allocated=(\d+) nproc=(\d+) fork_rc=(-1)$"
)
RE_RECOVER = re.compile(
    r"^XO020 RECOVER free=(\d+) expected=(\d+) delta=(-?\d+) nproc=(\d+)$"
)


def check(cond, message, errors):
    if not cond:
        errors.append(message)
    return bool(cond)


def pgoundup(x):
    return (x + PGSIZE - 1) & ~(PGSIZE - 1)


def parse(text):
    boot = None
    rows = []
    stop = None
    recover = None
    for line in text.splitlines():
        m = RE_BOOT.match(line)
        if m:
            boot = {
                "end": int(m.group(1), 16),
                "phystop": int(m.group(2), 16),
                "boot_free": int(m.group(3)),
            }
            continue
        m = RE_ROW.match(line)
        if m:
            rows.append({
                "phase": m.group(1),
                "level": int(m.group(2)),
                "free": int(m.group(3)),
                "allocated": int(m.group(4)),
                "nproc": int(m.group(5)),
                "user_pages": int(m.group(6)),
                "sz": int(m.group(7)),
            })
            continue
        m = RE_STOP.match(line)
        if m:
            stop = {
                "children": int(m.group(1)),
                "free": int(m.group(2)),
                "allocated": int(m.group(3)),
                "nproc": int(m.group(4)),
                "fork_rc": int(m.group(5)),
            }
            continue
        m = RE_RECOVER.match(line)
        if m:
            recover = {
                "free": int(m.group(1)),
                "expected": int(m.group(2)),
                "delta": int(m.group(3)),
                "nproc": int(m.group(4)),
            }
    return boot, rows, stop, recover


def by_phase(rows, phase):
    return [r for r in rows if r["phase"] == phase]


def verify(results):
    errors = []
    log_path = results / "run1.log"
    if not log_path.is_file():
        return {}, {}, ["missing run1.log"]
    text = log_path.read_text(encoding="utf-8")

    boot, rows, stop, recover = parse(text)
    if boot is None:
        errors.append("missing XO020 BOOT line")
    if stop is None:
        errors.append("missing XO020 LIMIT_STOP line")
    if recover is None:
        errors.append("missing XO020 RECOVER line")

    check("xv6 kernel panic" not in text, "kernel panic observed in transcript", errors)
    check("unknown sys call" not in text, "unknown syscall observed", errors)
    check("XO020 ALL_PHASES_DONE" in text, "missing XO020 ALL_PHASES_DONE", errors)

    commit = (results / "source-commit.txt").read_text().strip() if (results / "source-commit.txt").is_file() else ""
    env_text = (results / "environment.log").read_text() if (results / "environment.log").is_file() else ""
    check(commit == EXPECTED_COMMIT, f"source commit {commit!r} != {EXPECTED_COMMIT}", errors)
    check(EXPECTED_IMAGE in env_text, "environment.log lacks the expected image ID", errors)

    curve = {"phases": {}, "checks": {}}
    if boot is None:
        return curve, {}, errors

    # 1. Boot capacity must match the physical range formula.
    expected_boot = (boot["phystop"] - pgoundup(boot["end"])) // PGSIZE
    check(boot["phystop"] == PHYSTOP, f"phystop {hex(boot['phystop'])} != {hex(PHYSTOP)}", errors)
    check(boot["boot_free"] == expected_boot,
          f"boot_free {boot['boot_free']} != (PHYSTOP - pgoundup(end))/PGSIZE = {expected_boot}", errors)
    curve["boot"] = {
        "end": hex(boot["end"]),
        "pgend": hex(pgoundup(boot["end"])),
        "phystop": hex(boot["phystop"]),
        "boot_free": boot["boot_free"],
        "expected_boot_free": expected_boot,
    }

    # Every observed line must agree with allocated = boot_free - free.
    for r in rows:
        check(r["allocated"] == boot["boot_free"] - r["free"],
              f"{r['phase']} level={r['level']}: allocated {r['allocated']} != boot_free - free {boot['boot_free'] - r['free']}",
              errors)
    if stop is not None:
        check(stop["allocated"] == boot["boot_free"] - stop["free"],
              "LIMIT_STOP: allocated != boot_free - free", errors)

    # 2. Single-process heap load: every grown user page consumes a physical page,
    #    plus at most three intermediate page-table pages in Sv39.
    base = by_phase(rows, "BASE")
    heap = by_phase(rows, "HEAP")
    check(len(base) == 1, f"BASE row count {len(base)} != 1", errors)
    check([r["level"] for r in heap] == [0, 4, 8, 16, 32],
          f"HEAP levels {[r['level'] for r in heap]} != [0, 4, 8, 16, 32]", errors)
    if base and heap:
        base_row = base[0]
        check(base_row["nproc"] == BASE_NPROC,
              f"BASE nproc {base_row['nproc']} != {BASE_NPROC}", errors)
        heap_points = []
        prev = None
        for r in heap:
            check(r["nproc"] == BASE_NPROC,
                  f"HEAP level={r['level']} nproc {r['nproc']} != {BASE_NPROC}", errors)
            check(r["sz"] == base_row["sz"] + r["level"] * PGSIZE,
                  f"HEAP level={r['level']} sz {r['sz']} != base_sz + {r['level']}*4096", errors)
            check(r["user_pages"] == base_row["user_pages"] + r["level"],
                  f"HEAP level={r['level']} user_pages {r['user_pages']} != base + {r['level']}", errors)
            paid = base_row["free"] - r["free"]
            data_pages = r["user_pages"] - base_row["user_pages"]
            pt_pages = paid - data_pages
            check(paid >= data_pages,
                  f"HEAP level={r['level']} paid {paid} < user data pages {data_pages}", errors)
            check(0 <= pt_pages <= 3,
                  f"HEAP level={r['level']} page-table overhead {pt_pages} outside [0, 3]", errors)
            if prev is not None:
                check(r["free"] <= prev["free"],
                      f"HEAP level={r['level']} free increased from {prev['free']} to {r['free']}", errors)
                check(pt_pages >= prev["pt_pages"],
                      f"HEAP level={r['level']} page-table overhead decreased", errors)
            heap_points.append({
                "heap_pages": r["level"], "free": r["free"],
                "allocated": r["allocated"], "nproc": r["nproc"],
                "user_pages": r["user_pages"], "sz": r["sz"],
                "paid_from_base": paid, "data_pages": data_pages,
                "page_table_pages": pt_pages,
            })
            prev = dict(r, pt_pages=pt_pages)
        curve["phases"]["heap_load"] = heap_points

    # 3. Process-count fork tiers: exact linear law from the fork path.
    forkbase = by_phase(rows, "FORKBASE")
    tiers = by_phase(rows, "TIER")
    limits = by_phase(rows, "LIMIT")
    check(len(forkbase) == 1, f"FORKBASE row count {len(forkbase)} != 1", errors)
    check([r["level"] for r in tiers] == [0, 1, 2, 4, 8],
          f"TIER levels {[r['level'] for r in tiers]} != [0, 1, 2, 4, 8]", errors)
    check([r["level"] for r in limits] == [16, 32, 48],
          f"LIMIT levels {[r['level'] for r in limits]} != [16, 32, 48]", errors)

    per_child = None
    if forkbase and tiers and limits and stop is not None:
        fb = forkbase[0]
        u = fb["user_pages"]
        per_child = FORK_FIXED_OVERHEAD + u
        fork_base_free = fb["free"]
        fork_points = []
        for r in tiers + limits:
            c = r["level"]
            expected_free = fork_base_free - c * per_child
            check(r["nproc"] == BASE_NPROC + c,
                  f"{r['phase']} children={c}: nproc {r['nproc']} != {BASE_NPROC + c}", errors)
            check(r["free"] == expected_free,
                  f"{r['phase']} children={c}: free {r['free']} != expected {expected_free} "
                  f"(fork_base_free {fork_base_free} - {c} * ({FORK_FIXED_OVERHEAD} + {u}))", errors)
            check(r["user_pages"] == u,
                  f"{r['phase']} children={c}: parent user_pages {r['user_pages']} != {u}", errors)
            fork_points.append({
                "phase": r["phase"], "children": c, "nproc": r["nproc"],
                "free": r["free"], "allocated": r["allocated"],
                "expected_free": expected_free, "per_child_cost": per_child,
            })
        # Strict monotonicity across the distinct fork tiers.
        seen = []
        for r in tiers + limits:
            if not seen or r["level"] != seen[-1]["level"]:
                seen.append(r)
        for a, b in zip(seen, seen[1:]):
            check(b["free"] < a["free"],
                  f"fork trend not strictly decreasing: children {a['level']}->{b['level']} "
                  f"free {a['free']}->{b['free']}", errors)
        curve["phases"]["fork_tiers"] = fork_points

        # 4. Process cap hits NPROC long before physical memory runs out.
        max_children = NPROC - BASE_NPROC
        expected_stop_free = fork_base_free - max_children * per_child
        check(stop["children"] == max_children,
              f"LIMIT_STOP children {stop['children']} != NPROC-BASE_NPROC ({max_children})", errors)
        check(stop["nproc"] == NPROC,
              f"LIMIT_STOP nproc {stop['nproc']} != NPROC ({NPROC})", errors)
        check(stop["free"] == expected_stop_free,
              f"LIMIT_STOP free {stop['free']} != expected {expected_stop_free}", errors)
        check(stop["free"] > boot["boot_free"] // 2,
              f"LIMIT_STOP free {stop['free']} is not above half of boot_free", errors)
        curve["phases"]["limit_stop"] = {
            "children": stop["children"], "nproc": stop["nproc"],
            "free": stop["free"], "allocated": stop["allocated"],
            "expected_free": expected_stop_free,
            "remaining_free_ratio": round(stop["free"] / boot["boot_free"], 4),
        }

    # 5. Recovery closes the ledger: children return all 42*61 pages and the
    #    last pipe close returns the one pipe buffer page allocated after HEAP.
    if recover is not None and forkbase and heap:
        heap_end_free = heap[-1]["free"]
        fb = forkbase[0]
        expected_recover = heap_end_free
        check(recover["free"] == expected_recover,
              f"RECOVER free {recover['free']} != heap-end free {expected_recover}", errors)
        check(recover["expected"] == fb["free"],
              f"RECOVER expected {recover['expected']} != fork_base_free {fb['free']}", errors)
        check(recover["delta"] == 1,
              f"RECOVER delta {recover['delta']} != 1 (one pipe buffer page)", errors)
        check(recover["nproc"] == BASE_NPROC,
              f"RECOVER nproc {recover['nproc']} != {BASE_NPROC}", errors)
        curve["phases"]["recover"] = dict(recover, expected_heap_end_free=expected_recover,
                                          pipe_pages_released=1)

    curve["checks"] = {
        "per_child_pages": per_child,
        "fork_fixed_overhead": FORK_FIXED_OVERHEAD,
        "fork_copied_user_pages": forkbase[0]["user_pages"] if forkbase else None,
        "nproc": NPROC,
        "pgsize": PGSIZE,
    }
    return curve, {"boot": boot, "rows": rows, "stop": stop, "recover": recover}, errors


def write_curve(results, curve):
    (results / "memory-curve.json").write_text(
        json.dumps(curve, ensure_ascii=False, indent=2) + "\n", encoding="utf-8"
    )
    fields = ["phase", "tier", "processes", "heap_pages", "free_pages",
              "allocated_pages", "user_pages", "sz_bytes", "expected_free_pages"]
    with (results / "memory-curve.csv").open("w", newline="", encoding="utf-8") as fh:
        w = csv.DictWriter(fh, fieldnames=fields)
        w.writeheader()
        for p in curve["phases"].get("heap_load", []):
            w.writerow({
                "phase": "heap_load", "tier": p["heap_pages"], "processes": 1,
                "heap_pages": p["heap_pages"], "free_pages": p["free"],
                "allocated_pages": p["allocated"], "user_pages": p["user_pages"],
                "sz_bytes": p["sz"], "expected_free_pages": "",
            })
        for p in curve["phases"].get("fork_tiers", []):
            w.writerow({
                "phase": p["phase"], "tier": p["children"],
                "processes": p["nproc"], "heap_pages": 32,
                "free_pages": p["free"], "allocated_pages": p["allocated"],
                "user_pages": "", "sz_bytes": "",
                "expected_free_pages": p["expected_free"],
            })
        ls = curve["phases"].get("limit_stop")
        if ls:
            w.writerow({
                "phase": "limit_stop", "tier": ls["children"],
                "processes": ls["nproc"], "heap_pages": 32,
                "free_pages": ls["free"], "allocated_pages": ls["allocated"],
                "user_pages": "", "sz_bytes": "",
                "expected_free_pages": ls["expected_free"],
            })


def main():
    ap = argparse.ArgumentParser()
    ap.add_argument("--results", default="results/local-1")
    args = ap.parse_args()
    results = Path(args.results)
    text = (results / "run1.log").read_text(encoding="utf-8") if (results / "run1.log").is_file() else ""
    curve, parsed, errors = verify(results)
    write_curve(results, curve)
    (results / "parsed-results.json").write_text(
        json.dumps({"log": "run1.log", "data": parsed}, ensure_ascii=False, indent=2) + "\n",
        encoding="utf-8",
    )
    summary = {
        "log": "run1.log",
        "log_lines": len(text.splitlines()),
        "heap_points": len(curve["phases"].get("heap_load", [])),
        "fork_points": len(curve["phases"].get("fork_tiers", [])),
        "per_child_pages": curve["checks"].get("per_child_pages"),
        "fork_fixed_overhead": FORK_FIXED_OVERHEAD,
        "fork_copied_user_pages": curve["checks"].get("fork_copied_user_pages"),
        "nproc": NPROC,
        "errors": errors,
        "result": "PASS" if not errors else "FAIL",
    }
    (results / "verified-summary.json").write_text(
        json.dumps(summary, ensure_ascii=False, indent=2) + "\n", encoding="utf-8"
    )
    for e in errors:
        print("FAIL:", e)
    print(
        f"[xo020] verify {summary['result']} heap_points={summary['heap_points']} "
        f"fork_points={summary['fork_points']} per_child_pages={summary['per_child_pages']} "
        f"errors={len(errors)}"
    )
    return 0 if not errors else 1


if __name__ == "__main__":
    raise SystemExit(main())
