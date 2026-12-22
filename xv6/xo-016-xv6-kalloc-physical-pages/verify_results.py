#!/usr/bin/env python3
"""Validate every xo016 allocator event and the complete usertests result set."""

import argparse
import json
import re
from pathlib import Path

KV = re.compile(r"([A-Za-z0-9_]+)=([^\s]+)")
EVENT = re.compile(r"^XO016 ([A-Z]+) (.*)$")
TEST_START = re.compile(r"^test ([A-Za-z0-9_]+):(.*)$")


def parse_events(text):
    events = []
    for line in text.splitlines():
        match = EVENT.match(line.strip())
        if not match:
            continue
        fields = dict(KV.findall(match.group(2)))
        events.append({"event": match.group(1), "fields": fields})
    return events


def number(fields, key):
    return int(fields[key], 0)


def parse_tests(text):
    order = []
    outcomes = {}
    current = None

    for line in text.splitlines():
        match = TEST_START.match(line)
        if match:
            name = match.group(1)
            remainder = match.group(2)
            if name not in outcomes:
                order.append(name)
            outcomes[name] = "unfinished"
            current = name
            if re.search(r"(?:^|\s)OK\s*$", remainder):
                outcomes[name] = "OK"
                current = None
            elif "FAILED" in remainder:
                outcomes[name] = "FAILED"
                current = None
            continue
        if current is None:
            continue
        if line.strip() == "OK" or re.search(r"(?:^|\s)OK\s*$", line):
            outcomes[current] = "OK"
            current = None
        elif line.strip() == "FAILED" or "FAILED" in line:
            outcomes[current] = "FAILED"
            current = None
    return order, outcomes


def main():
    parser = argparse.ArgumentParser()
    parser.add_argument("--results", required=True)
    parser.add_argument("--phases", default="trace regression")
    args = parser.parse_args()
    results = Path(args.results)
    phases = args.phases.split()
    errors = []
    checks = 0
    summary = {"results_dir": str(results), "phases": phases}

    def check(condition, message):
        nonlocal checks
        checks += 1
        if not condition:
            errors.append(message)

    if "trace" in phases:
        trace_path = results / "trace.log"
        if not trace_path.is_file():
            errors.append("trace.log is missing")
        else:
            text = trace_path.read_text(encoding="utf-8", errors="replace")
            events = parse_events(text)
            by_type = {}
            for event in events:
                by_type.setdefault(event["event"], []).append(event["fields"])

            def one(name):
                rows = by_type.get(name, [])
                check(len(rows) == 1, f"expected one {name} event, got {len(rows)}")
                return rows[0] if len(rows) == 1 else None

            boot = one("BOOT")
            init = one("INIT")
            guard = one("GUARD")
            restore = one("RESTORE")
            done = one("DONE")
            seq_alloc = by_type.get("ALLOC", [])
            # ALLOC rows from both phases are distinguished by phase.
            seq_alloc = [r for r in seq_alloc if r.get("phase") == "seq"]
            lifo_alloc = [r for r in by_type.get("ALLOC", []) if r.get("phase") == "lifo"]
            seq_free = [r for r in by_type.get("FREE", []) if r.get("phase") == "seq"]
            final_free = [r for r in by_type.get("FREE", []) if r.get("phase") == "final"]
            inter = by_type.get("INTER", [])

            check(len(seq_alloc) == 4, f"seq ALLOC count={len(seq_alloc)}, expected 4")
            check(len(lifo_alloc) == 4, f"lifo ALLOC count={len(lifo_alloc)}, expected 4")
            check(len(seq_free) == 4, f"seq FREE count={len(seq_free)}, expected 4")
            check(len(final_free) == 4, f"final FREE count={len(final_free)}, expected 4")
            check(len(inter) == 2, f"INTER count={len(inter)}, expected 2")
            check("xv6 kernel panic" not in text, "kernel panic appears in trace log")

            initial = None
            pages = []
            lifo_order = []
            final_len = None

            if boot and init:
                pgend = number(boot, "pgend")
                phystop = number(boot, "phystop")
                pgsize = number(boot, "pgsize")
                end = number(boot, "end")
                expected = (phystop - pgend) // pgsize
                check(pgsize == 4096, f"PGSIZE={pgsize}, expected 4096")
                check(pgend >= end and pgend % pgsize == 0,
                      f"pgend={pgend:#x} is not the rounded end of {end:#x}")
                check((phystop - pgend) % pgsize == 0,
                      "PHYSTOP-PGROUNDUP(end) is not an exact number of pages")
                initial = number(init, "len")
                check(initial == expected,
                      f"initial freelist={initial}, formula expects {expected}")
                check(number(init, "expected") == expected,
                      "INIT expected field does not match BOOT addresses")
                check(number(init, "match") == 1, "INIT match=0")
                summary.update({
                    "end": hex(end), "pgend": hex(pgend),
                    "phystop": hex(phystop), "pgsize": pgsize,
                    "expected_free_pages": expected,
                    "initial_free_pages": initial,
                    "initial_head": init["head"],
                })

            if guard:
                for key in ("unaligned", "below_end", "at_phystop", "above_phystop"):
                    check(number(guard, key) == 1, f"GUARD {key} was not rejected")
                check(number(guard, "valid_accepted") == 1,
                      "GUARD valid freelist head was rejected")

            if initial is not None and len(seq_alloc) == 4:
                head_before = number(init, "head")
                for i, row in enumerate(seq_alloc):
                    pa = number(row, "pa")
                    pages.append(pa)
                    check(row.get("i") == str(i), f"seq ALLOC index mismatch at {i}")
                    check(number(row, "old") == head_before,
                          f"seq ALLOC {i} old={row['old']}, expected head {head_before:#x}")
                    check(number(row, "len") == initial - i - 1,
                          f"seq ALLOC {i} len={row['len']}, expected {initial - i - 1}")
                    check(number(row, "pop_ok") == 1, f"seq ALLOC {i} pop_ok=0")
                    check(number(row, "len_ok") == 1, f"seq ALLOC {i} len_ok=0")
                    check(number(row, "fill_ok") == 1, f"seq ALLOC {i} fill_ok=0")
                    check(pa % 4096 == 0, f"seq ALLOC {i} PA {pa:#x} is not aligned")
                    check(number(boot, "pgend") <= pa < number(boot, "phystop"),
                          f"seq ALLOC {i} PA {pa:#x} outside allocatable RAM")
                    check(number(row, "fill0") == 0x0505050505050505,
                          f"seq ALLOC {i} fill0={row['fill0']}")
                    check(number(row, "fill8") == 5, f"seq ALLOC {i} byte8 != 5")
                    head_after = number(row, "head")
                    check(head_after == number(row, "old_next"),
                          f"seq ALLOC {i} head did not advance to old next")
                    if i < 3:
                        # No other allocator operation occurs between these lines.
                        next_pa = number(seq_alloc[i + 1], "pa")
                        check(head_after == next_pa,
                              f"seq ALLOC {i} head {head_after:#x} != next PA {next_pa:#x}")
                    head_before = head_after
                check(len(set(pages)) == 4, "four seq ALLOC pointers are not distinct")
                summary["seq_pages"] = [hex(pa) for pa in pages]

                for i, row in enumerate(seq_free):
                    pa = number(row, "pa")
                    check(pa == pages[i],
                          f"seq FREE {i} PA {pa:#x} != A{i} {pages[i]:#x}")
                    check(number(row, "old") == head_before,
                          f"seq FREE {i} old head mismatch")
                    check(number(row, "len") == initial - 3 + i,
                          f"seq FREE {i} len={row['len']}, expected {initial - 3 + i}")
                    check(number(row, "head") == pa, f"seq FREE {i} head != freed PA")
                    check(number(row, "next") == number(row, "old"),
                          f"seq FREE {i} next != old head")
                    check(number(row, "byte8") == 1, f"seq FREE {i} byte8 != 1")
                    check(number(row, "link_ok") == 1, f"seq FREE {i} link_ok=0")
                    check(number(row, "fill_ok") == 1, f"seq FREE {i} fill_ok=0")
                    head_before = pa

                check(number(seq_free[-1], "len") == initial,
                      "free-list length did not return to initial after A0..A3 free")

                for i, row in enumerate(lifo_alloc):
                    pa = number(row, "pa")
                    expected_pa = pages[3 - i]
                    lifo_order.append(pa)
                    check(pa == expected_pa,
                          f"LIFO ALLOC {i} PA {pa:#x}, expected {expected_pa:#x}")
                    check(number(row, "expected") == expected_pa,
                          f"LIFO ALLOC {i} expected field mismatch")
                    check(number(row, "lifo_match") == 1, f"LIFO ALLOC {i} match=0")
                    check(number(row, "len") == initial - i - 1,
                          f"LIFO ALLOC {i} len={row['len']}, expected {initial - i - 1}")
                    check(number(row, "fill_ok") == 1, f"LIFO ALLOC {i} fill_ok=0")
                    check(number(row, "fill0") == 0x0505050505050505,
                          f"LIFO ALLOC {i} fill0={row['fill0']}")
                    check(number(row, "fill8") == 5, f"LIFO ALLOC {i} byte8 != 5")
                    check(pa == head_before,
                          f"LIFO ALLOC {i} PA is not the previous chain head")
                    if i < 3:
                        check(number(row, "head") == number(lifo_alloc[i + 1], "pa"),
                              f"LIFO ALLOC {i} head does not point to the next returned page")
                    else:
                        check(number(row, "head") == number(seq_alloc[-1], "head"),
                              "LIFO ALLOC final head does not match the untouched remainder")
                    head_before = number(row, "head")
                summary["lifo_order"] = [hex(pa) for pa in lifo_order]
                check(lifo_order == list(reversed(pages)),
                      "second allocation order is not A3,A2,A1,A0")

                for i, row in enumerate(final_free):
                    pa = number(row, "pa")
                    check(pa == pages[3 - i], f"final FREE {i} PA mismatch")
                    check(number(row, "old") == head_before,
                          f"final FREE {i} old head mismatch")
                    check(number(row, "len") == initial - 3 + i,
                          f"final FREE {i} len={row['len']}, expected {initial - 3 + i}")
                    check(number(row, "head") == pa, f"final FREE {i} head mismatch")
                    check(number(row, "next") == number(row, "old"),
                          f"final FREE {i} next mismatch")
                    check(number(row, "link_ok") == 1, f"final FREE {i} link_ok=0")
                    head_before = pa

            if restore and initial is not None:
                check(number(restore, "len") == initial, "RESTORE len != initial")
                check(number(restore, "expected") == initial,
                      "RESTORE expected != initial")
                check(number(restore, "restored") == 1, "RESTORE restored=0")
                for i in range(4):
                    check(number(restore, f"c{i}") == 1,
                          f"RESTORE c{i} is not exactly one")
                final_len = number(restore, "len")

            if len(inter) == 2 and len(pages) == 4:
                pair, alloc = inter
                low = number(pair, "low")
                high = number(pair, "high")
                check(low == pages[0] and high == pages[1],
                      "INTER pair is not A0/A1")
                check(number(pair, "high_next") == low,
                      "INTER high neighbor does not link to low")
                check(number(pair, "low_next") == pages[2],
                      "INTER low next is not A2")
                check(number(pair, "len") == initial,
                      "INTER free_pair did not restore initial length")
                check(number(pair, "third") == pages[2],
                      "INTER third is not A2")
                a0 = number(alloc, "alloc0")
                a1 = number(alloc, "alloc1")
                a2 = number(alloc, "alloc2")
                check((a0, a1, a2) == (pages[1], pages[0], pages[2]),
                      "INTER allocation order is not A1,A0,A2")
                check(number(alloc, "len") == initial - 3,
                      f"INTER alloc len={alloc['len']}, expected {initial - 3}")
                summary["interleave_order"] = [hex(a0), hex(a1), hex(a2)]

            if done and initial is not None:
                final_len = number(done, "final")
                check(number(done, "initial") == initial, "DONE initial mismatch")
                check(final_len == initial, "DONE final length != initial")
                check(number(done, "failures") == 0,
                      f"DONE failures={done['failures']}")
                check(done.get("result") == "PASS", "DONE result is not PASS")

            summary["final_free_pages"] = final_len
            summary["event_count"] = len(events)
            (results / "parsed-trace.json").write_text(
                json.dumps(events, ensure_ascii=False, indent=2) + "\n",
                encoding="utf-8",
            )

    if "regression" in phases:
        log_path = results / "usertests-cpus1.log"
        if not log_path.is_file():
            errors.append("usertests-cpus1.log is missing")
        else:
            text = log_path.read_text(encoding="utf-8", errors="replace")
            order, outcomes = parse_tests(text)
            inventory = []
            inventory_path = results / "test-inventory.txt"
            if inventory_path.is_file():
                for line in inventory_path.read_text(encoding="utf-8").splitlines():
                    if ":" in line:
                        group, name = line.split(":", 1)
                        inventory.append({"group": group, "name": name})
            check(len(order) == 75, f"usertests started {len(order)} tests, expected 75")
            check(len(set(order)) == len(order), "duplicate usertests start lines")
            check(all(outcomes.get(name) == "OK" for name in order),
                  "one or more usertests did not finish with OK")
            check("ALL TESTS PASSED" in text, "ALL TESTS PASSED marker missing")
            check("SOME TESTS FAILED" not in text, "SOME TESTS FAILED marker present")
            rc_match = re.search(r"XO016_USERTESTS_RC=(-?\d+)", text)
            if rc_match:
                rc = int(rc_match.group(1))
                rc_basis = "guest status echo"
            elif "ALL TESTS PASSED" in text and all(
                    outcomes.get(name) == "OK" for name in order):
                # xv6 echo prints $? literally. The fixed usertests.c reaches
                # exit(0) only through the ALL TESTS PASSED branch.
                rc = 0
                rc_basis = "ALL TESTS PASSED branch calls exit(0) in user/usertests.c"
            elif "SOME TESTS FAILED" in text or "NO TESTS EXECUTED" in text:
                rc = 1
                rc_basis = "failure branch calls exit(1) in user/usertests.c"
            else:
                rc = None
                rc_basis = "no terminal test marker"
            check(rc == 0, f"usertests exit status={rc}, expected 0")
            check("xv6 kernel panic" not in text, "kernel panic in usertests log")

            before_manifest = results / "source-before.sha256"
            restored_manifest = results / "source-restored.sha256"
            if before_manifest.is_file() and restored_manifest.is_file():
                before_text = before_manifest.read_text(encoding="utf-8")
                restored_text = restored_manifest.read_text(encoding="utf-8")
                check(before_text == restored_text,
                      "restored source hash manifest differs from the baseline")
                check(" user/usertests.c" in restored_text,
                      "baseline manifest does not cover user/usertests.c")

            if inventory:
                expected_names = [item["name"] for item in inventory]
                check(order == expected_names,
                      "usertests execution order differs from the 75-item inventory")

            test_rows = []
            for item in inventory:
                name = item["name"]
                test_rows.append({
                    "group": item["group"], "name": name,
                    "status": outcomes.get(name, "missing"),
                })
            if not inventory:
                test_rows = [
                    {"group": "unknown", "name": name, "status": outcomes[name]}
                    for name in order
                ]
            (results / "usertests-results.json").write_text(
                json.dumps(test_rows, ensure_ascii=False, indent=2) + "\n",
                encoding="utf-8",
            )
            (results / "usertests-results.tsv").write_text(
                "group\tname\tstatus\n" +
                "".join(f"{row['group']}\t{row['name']}\t{row['status']}\n"
                        for row in test_rows),
                encoding="utf-8",
            )

            timing = None
            timing_match = re.search(
                r"XO016_QEMU phase=regression start_ns=(\d+) end_ns=(\d+) "
                r"elapsed_ms=(\d+) qemu_rc=(-?\d+)", text)
            if timing_match:
                timing = {
                    "elapsed_ms": int(timing_match.group(3)),
                    "qemu_rc": int(timing_match.group(4)),
                }
            metadata = {}
            metadata_path = results / "usertests-cpus1.json"
            if metadata_path.is_file():
                metadata = json.loads(metadata_path.read_text(encoding="utf-8"))
            summary["usertests"] = {
                "started": len(order),
                "ok": sum(outcomes.get(name) == "OK" for name in order),
                "failed": sum(outcomes.get(name) == "FAILED" for name in order),
                "unfinished": sum(outcomes.get(name) == "unfinished" for name in order),
                "exit_status": rc,
                "exit_status_basis": rc_basis,
                "timing": timing,
                "command_phase_seconds": metadata.get("command_phase_seconds"),
                "session_wall_seconds": metadata.get("session_wall_seconds"),
                "driver_status": metadata.get("status"),
            }

    summary["checks"] = checks
    summary["errors"] = errors
    summary["ok"] = not errors
    (results / "verified-summary.json").write_text(
        json.dumps(summary, ensure_ascii=False, indent=2) + "\n",
        encoding="utf-8",
    )

    if errors:
        for error in errors:
            print(f"XO016_VERIFY FAIL {error}")
        print(f"XO016_VERIFY checks={checks} errors={len(errors)}")
        return 1

    print(
        f"XO016_VERIFY OK checks={checks} initial={summary.get('initial_free_pages')} "
        f"final={summary.get('final_free_pages')} "
        f"lifo={len(summary.get('lifo_order', []))} "
        f"usertests={summary.get('usertests', {}).get('ok', 'skipped')}"
    )
    return 0


if __name__ == "__main__":
    raise SystemExit(main())
