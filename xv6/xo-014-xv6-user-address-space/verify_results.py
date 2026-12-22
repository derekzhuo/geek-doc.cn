#!/usr/bin/env python3
"""Verify user PTE traces and the restored, complete usertests run."""

import argparse
import json
import re
from pathlib import Path

ANSI_ESCAPE = re.compile(r"\x1b\[[0-?]*[ -/]*[@-~]")
TEST_START = re.compile(r"^test ([A-Za-z0-9_]+):(.*)$")
PAGE = 4096
MAXVA = 1 << 38
TRAMPOLINE = MAXVA - PAGE
TRAPFRAME = TRAMPOLINE - PAGE
USERSTACK = 1

INFO_RE = re.compile(
    r"XO014 INFO event=([0-9a-f]+) phase=(\S+) pid=(\d+) name=(\S+) "
    r"sz=([0-9a-f]+) root=([0-9a-f]+) trapframe_pa=([0-9a-f]+) "
    r"userstack=(\d+) n=(-?\d+) t=(\d+) aux=([0-9a-f]+)"
)
MAP_RE = re.compile(
    r"XO014 MAP event=([0-9a-f]+) va=([0-9a-f]+) pa=([0-9a-f]+) "
    r"pte=([0-9a-f]+) flags=([0-9a-f]+) V=(\d) R=(\d) W=(\d) X=(\d) U=(\d)"
)
AT_RE = re.compile(
    r"XO014 AT_SZ event=([0-9a-f]+) va=([0-9a-f]+) pte=([0-9a-f]+)"
)
END_RE = re.compile(r"XO014 END event=([0-9a-f]+)")


def clean_log(path):
    text = path.read_text(encoding="utf-8", errors="replace")
    return ANSI_ESCAPE.sub("", text).replace("\r\n", "\n").replace("\r", "\n")


def align_up(value):
    return (value + PAGE - 1) & ~(PAGE - 1)


def parse_trace(text, errors):
    events = {}
    order = []
    for match in INFO_RE.finditer(text):
        (event_hex, phase, pid, name, size, root, trapframe_pa,
         userstack, n, t, aux) = match.groups()
        event = int(event_hex, 16)
        if event in events:
            errors.append(f"duplicate INFO event {event}")
            continue
        events[event] = {
            "event": event,
            "phase": phase,
            "pid": int(pid),
            "name": name,
            "sz": int(size, 16),
            "root": int(root, 16),
            "trapframe_pa": int(trapframe_pa, 16),
            "userstack": int(userstack),
            "n": int(n),
            "t": int(t),
            "aux": int(aux, 16),
            "maps": {},
            "at_sz": None,
            "ended": False,
        }
        order.append(event)

    for match in MAP_RE.finditer(text):
        (event_hex, va_hex, pa_hex, pte_hex, flags_hex,
         v, r, w, x, u) = match.groups()
        event = int(event_hex, 16)
        if event not in events:
            errors.append(f"MAP for unknown event {event}")
            continue
        va, pa, pte, flags = (int(value, 16) for value in (va_hex, pa_hex, pte_hex, flags_hex))
        maps = events[event]["maps"]
        if va in maps:
            errors.append(f"event {event}: duplicate VA {va:#x}")
        item = {
            "va": va, "pa": pa, "pte": pte, "flags": flags,
            "V": int(v), "R": int(r), "W": int(w), "X": int(x), "U": int(u),
        }
        maps[va] = item
        if va & (PAGE - 1) or pa & (PAGE - 1):
            errors.append(f"event {event}: unaligned MAP {va:#x} -> {pa:#x}")
        if int(v) != 1:
            errors.append(f"event {event}: valid scan returned V=0 at {va:#x}")
        expected = int(v) | (int(r) << 1) | (int(w) << 2) | (int(x) << 3) | (int(u) << 4)
        if flags & 0x1F != expected:
            errors.append(f"event {event}: flag decode mismatch at {va:#x}")
        if pte & 0x3FF != flags:
            errors.append(f"event {event}: raw PTE low bits differ at {va:#x}")

    for match in AT_RE.finditer(text):
        event = int(match.group(1), 16)
        if event not in events:
            errors.append(f"AT_SZ for unknown event {event}")
            continue
        if events[event]["at_sz"] is not None:
            errors.append(f"event {event}: duplicate AT_SZ")
        events[event]["at_sz"] = {
            "va": int(match.group(2), 16),
            "pte": int(match.group(3), 16),
        }

    for match in END_RE.finditer(text):
        event = int(match.group(1), 16)
        if event not in events:
            errors.append(f"END for unknown event {event}")
        else:
            events[event]["ended"] = True

    for event in order:
        item = events[event]
        if not item["ended"] or item["at_sz"] is None or not item["maps"]:
            errors.append(f"event {event}: incomplete dump")
        if item["userstack"] != USERSTACK:
            errors.append(f"event {event}: USERSTACK={item['userstack']}")
        if item["root"] & (PAGE - 1):
            errors.append(f"event {event}: unaligned root PA")
    return [events[event] for event in order]


def check_high_pages(event, trampoline_pa, errors):
    maps = event["maps"]
    tramp = maps.get(TRAMPOLINE)
    trapframe = maps.get(TRAPFRAME)
    label = f"event {event['event']} {event['name']}"
    if tramp is None:
        errors.append(f"{label}: missing TRAMPOLINE")
    else:
        if (tramp["R"], tramp["W"], tramp["X"], tramp["U"]) != (1, 0, 1, 0):
            errors.append(f"{label}: wrong TRAMPOLINE permissions")
        if trampoline_pa is not None and tramp["pa"] != trampoline_pa:
            errors.append(f"{label}: TRAMPOLINE PA differs from kernel symbol")
    if trapframe is None:
        errors.append(f"{label}: missing TRAPFRAME")
    else:
        if (trapframe["R"], trapframe["W"], trapframe["X"], trapframe["U"]) != (1, 1, 0, 0):
            errors.append(f"{label}: wrong TRAPFRAME permissions")
        if trapframe["pa"] != event["trapframe_pa"]:
            errors.append(f"{label}: trapframe PA does not match INFO")
    for va in maps:
        if va < TRAPFRAME:
            continue
        if va not in (TRAPFRAME, TRAMPOLINE):
            errors.append(f"{label}: unexpected high or kernel mapping {va:#x}")


def check_elf_permissions(event, elf, errors):
    label = f"event {event['event']} {event['name']}"
    for load in elf["loads"]:
        start = load["vaddr"]
        end = align_up(load["vaddr"] + load["memsz"])
        want_w = 1 if load["flags"] & 2 else 0
        want_x = 1 if load["flags"] & 1 else 0
        va = start
        while va < end:
            pte = event["maps"].get(va)
            if pte is None:
                errors.append(f"{label}: PT_LOAD page {va:#x} is absent")
            elif (pte["R"], pte["W"], pte["X"], pte["U"]) != (1, want_w, want_x, 1):
                errors.append(
                    f"{label}: PT_LOAD page {va:#x} permissions "
                    f"R{pte['R']}W{pte['W']}X{pte['X']}U{pte['U']}, "
                    f"expected R1W{want_w}X{want_x}U1"
                )
            va += PAGE


def summarize_exec(event, elf, errors):
    name = event["name"]
    size = event["sz"]
    expected_size = align_up(elf["max_end"]) + (USERSTACK + 1) * PAGE
    label = f"event {event['event']} {name}"
    if size != expected_size:
        errors.append(f"{label}: sz={size:#x}, expected {expected_size:#x}")
    if size & (PAGE - 1):
        errors.append(f"{label}: post-exec sz is not page aligned")
    guard = size - (USERSTACK + 1) * PAGE
    expected_low = set(range(0, size, PAGE))
    actual_low = {va for va in event["maps"] if va < TRAPFRAME}
    if actual_low != expected_low:
        errors.append(
            f"{label}: low VA set differs; missing={sorted(expected_low - actual_low)[:8]} "
            f"extra={sorted(actual_low - expected_low)[:8]}"
        )
    check_elf_permissions(event, elf, errors)
    low_no_u = [va for va in actual_low if event["maps"][va]["U"] == 0]
    if low_no_u != [guard]:
        errors.append(f"{label}: low U=0 pages {[hex(x) for x in low_no_u]}, expected [{guard:#x}]")
    guard_pte = event["maps"].get(guard)
    if guard_pte is not None:
        if not (guard_pte["V"] and guard_pte["R"] and guard_pte["W"]):
            errors.append(f"{label}: guard is not a valid supervisor RW page")
        if guard_pte["U"] != 0 or guard_pte["X"] != 0:
            errors.append(f"{label}: guard has wrong U/X bits")
    for va in range(guard + PAGE, size, PAGE):
        pte = event["maps"].get(va)
        if pte is None or (pte["R"], pte["W"], pte["X"], pte["U"]) != (1, 1, 0, 1):
            errors.append(f"{label}: user stack page {va:#x} has wrong permissions")
    at_sz = event["at_sz"]
    if at_sz["va"] != size or at_sz["pte"] & 1:
        errors.append(f"{label}: page at sz={size:#x} is not absent")
    return {
        "pid": event["pid"],
        "event": event["event"],
        "sz": f"{size:#x}",
        "root_pa": f"{event['root']:#x}",
        "trapframe_pa": f"{event['trapframe_pa']:#x}",
        "text_data_bss_end": f"{elf['max_end']:#x}",
        "guard_va": f"{guard:#x}",
        "guard_pte": f"{guard_pte['pte']:#x}" if guard_pte else None,
        "guard_u": guard_pte["U"] if guard_pte else None,
        "stack_va": f"{guard + PAGE:#x}",
        "stack_pa": f"{event['maps'][guard + PAGE]['pa']:#x}" if guard + PAGE in event["maps"] else None,
        "low_pages": len(actual_low),
        "at_sz_pte": f"{at_sz['pte']:#x}",
    }


def verify_trace(results, errors):
    path = results / "trace.log"
    if not path.is_file():
        return None
    text = clean_log(path)
    metadata_path = results / "trace.json"
    if metadata_path.is_file():
        metadata = json.loads(metadata_path.read_text(encoding="utf-8"))
        if metadata.get("status") != "completed":
            errors.append(f"trace status is {metadata.get('status')}")
        if metadata.get("timing", {}).get("qemu_rc") != 0:
            errors.append("trace QEMU did not exit with rc=0")
    zero_match = re.search(r"XO014_USER begin pid=\d+ zero=([0-9a-fA-F]+)", text)
    if not zero_match:
        errors.append("missing probe read from user VA 0")
    if "XO014_USER done" not in text:
        errors.append("probe did not finish")

    events = parse_trace(text, errors)
    elf_path = results / "elf-segments.json"
    symbols_path = results / "kernel-symbols.txt"
    if not elf_path.is_file() or not symbols_path.is_file():
        errors.append("missing ELF segments or kernel symbols")
        return None
    elf_data = json.loads(elf_path.read_text(encoding="utf-8"))
    if elf_data.get("page_size") != PAGE:
        errors.append("unexpected ELF collector page size")
    expected_word = elf_data["programs"]["xo014probe"].get("va0_initial_word")
    if not zero_match or expected_word is None:
        errors.append("cannot compare VA 0 with the first PT_LOAD file word")
    elif int(zero_match.group(1), 16) != expected_word:
        errors.append(
            f"VA 0 word {int(zero_match.group(1), 16):#x} differs from "
            f"first PT_LOAD word {expected_word:#x}"
        )
    symbols = symbols_path.read_text(encoding="utf-8")
    symbol_match = re.search(r"^([0-9a-f]+)\s+[tT]\s+trampoline$", symbols, re.M)
    if not symbol_match:
        errors.append("cannot find trampoline symbol")
        trampoline_pa = None
    else:
        trampoline_pa = int(symbol_match.group(1), 16)

    for event in events:
        check_high_pages(event, trampoline_pa, errors)

    by_name = {}
    for name in ("init", "sh", "xo014probe"):
        matches = [event for event in events if event["phase"] == "exec" and event["name"] == name]
        if len(matches) != 1:
            errors.append(f"expected one exec dump for {name}, found {len(matches)}")
        else:
            by_name[name] = matches[0]

    processes = {}
    for name, event in by_name.items():
        processes[name] = summarize_exec(event, elf_data["programs"][name], errors)

    probe = by_name.get("xo014probe")
    sbrk_events = [
        event for event in events
        if event["name"] == "xo014probe" and event["phase"] == "sbrk"
    ]
    fault_events = [
        event for event in events
        if event["name"] == "xo014probe" and event["phase"] == "lazy-fault"
    ]
    sbrk_summary = []
    if probe and len(sbrk_events) == 3:
        base = probe["sz"]
        expected = [
            (3 * PAGE, 1, base + 3 * PAGE),
            (2 * PAGE, 2, base + 5 * PAGE),
            (-5 * PAGE, 1, base),
        ]
        base_low = {va for va in probe["maps"] if va < TRAPFRAME}
        previous_low = set(base_low)
        for index, (event, (n, t, new_size)) in enumerate(zip(sbrk_events, expected), 1):
            if (event["n"], event["t"], event["sz"]) != (n, t, new_size):
                errors.append(
                    f"sbrk {index}: n/t/sz={event['n']}/{event['t']}/{event['sz']:#x}, "
                    f"expected {n}/{t}/{new_size:#x}"
                )
            low = {va for va in event["maps"] if va < TRAPFRAME}
            if index == 1 and len(low) != len(previous_low) + 3:
                errors.append("eager sbrk did not add exactly three low pages")
            if index == 2 and low != previous_low:
                errors.append("lazy sbrk changed the leaf mapping set before access")
            if index == 3 and low != base_low:
                errors.append("shrink did not restore the original low VA set")
            at_sz = event["at_sz"]
            if at_sz["va"] != new_size or at_sz["pte"] & 1:
                errors.append(f"sbrk {index}: AT_SZ is not absent at {new_size:#x}")
            sbrk_summary.append({
                "event": event["event"], "n": n, "type": t,
                "old_sz": f"{event['aux']:#x}", "new_sz": f"{event['sz']:#x}",
                "low_pages": len(low), "at_sz_pte": f"{at_sz['pte']:#x}",
            })
            previous_low = low
    else:
        errors.append(f"expected three probe sbrk dumps, found {len(sbrk_events)}")

    fault_summary = []
    if probe and len(fault_events) == 2 and len(sbrk_events) >= 2:
        lazy_start = sbrk_events[1]["aux"]
        for index, (event, expected_va) in enumerate(
            zip(fault_events, (lazy_start, lazy_start + PAGE)), 1
        ):
            if event["aux"] != expected_va:
                errors.append(f"lazy fault {index}: fault VA {event['aux']:#x}, expected {expected_va:#x}")
            pte = event["maps"].get(expected_va)
            if pte is None or (pte["R"], pte["W"], pte["X"], pte["U"]) != (1, 1, 0, 1):
                errors.append(f"lazy fault {index}: mapped page has wrong permissions")
            fault_summary.append({
                "event": event["event"], "va": f"{expected_va:#x}",
                "pa": f"{pte['pa']:#x}" if pte else None,
                "pte": f"{pte['pte']:#x}" if pte else None,
            })
    else:
        errors.append(f"expected two lazy-fault dumps, found {len(fault_events)}")

    parsed = {
        "constants": {
            "MAXVA": f"{MAXVA:#x}",
            "TRAMPOLINE": f"{TRAMPOLINE:#x}",
            "TRAPFRAME": f"{TRAPFRAME:#x}",
            "USERSTACK": USERSTACK,
        },
        "trampoline_pa_once": f"{trampoline_pa:#x}" if trampoline_pa is not None else None,
        "events": events,
    }
    (results / "parsed-trace.json").write_text(
        json.dumps(parsed, ensure_ascii=False, indent=2) + "\n", encoding="utf-8"
    )
    return {
        "events": len(events),
        "processes": processes,
        "sbrk": sbrk_summary,
        "lazy_faults": fault_summary,
        "trampoline_pa_once": f"{trampoline_pa:#x}" if trampoline_pa is not None else None,
    }


def parse_test_order(text):
    order = []
    outcomes = {}
    current = None
    for line in text.splitlines():
        match = TEST_START.match(line)
        if match:
            current = match.group(1)
            if current not in outcomes:
                order.append(current)
            outcomes[current] = "unfinished"
        if current is None:
            continue
        stripped = line.strip()
        if stripped == "OK" or re.search(r"(?:^|\s)OK$", line):
            outcomes[current] = "OK"
            current = None
        elif stripped == "FAILED" or re.search(r"(?:^|\s)FAILED$", line):
            outcomes[current] = "FAILED"
            current = None
    return order, outcomes


def verify_regression(results, errors):
    log_path = results / "usertests-cpus1.log"
    json_path = results / "usertests-cpus1.json"
    if not log_path.is_file() or not json_path.is_file():
        return None
    text = clean_log(log_path)
    metadata = json.loads(json_path.read_text(encoding="utf-8"))
    inventory_path = results / "test-inventory.txt"
    inventory = []
    if inventory_path.is_file():
        for line in inventory_path.read_text(encoding="utf-8").splitlines():
            if ":" in line:
                inventory.append(line.split(":", 1)[1])
    else:
        errors.append("missing test-inventory.txt")

    order, outcomes = parse_test_order(text)
    if metadata.get("status") != "passed":
        errors.append(f"regression status is {metadata.get('status')}")
    if "ALL TESTS PASSED" not in text:
        errors.append("regression log lacks ALL TESTS PASSED")
    if inventory and order != inventory:
        missing = sorted(set(inventory) - set(order))
        extra = sorted(set(order) - set(inventory))
        errors.append(
            f"test order/inventory mismatch: {len(order)} started, "
            f"{len(inventory)} expected, missing={missing}, extra={extra}"
        )
    ok = sum(outcomes.get(name) == "OK" for name in order)
    failed = sum(outcomes.get(name) == "FAILED" for name in order)
    unfinished = sum(outcomes.get(name) == "unfinished" for name in order)
    if len(inventory) != 75 or ok != 75 or failed or unfinished:
        errors.append(f"expected 75/75 OK, got ok={ok} failed={failed} unfinished={unfinished}")
    timing = metadata.get("timing") or {}
    if timing.get("qemu_rc") != 0:
        errors.append("regression QEMU rc is nonzero")
    return {
        "status": metadata.get("status"),
        "inventory": len(inventory),
        "started": len(order),
        "ok": ok,
        "failed": failed,
        "unfinished": unfinished,
        "test_phase_seconds": metadata.get("command_phase_seconds"),
        "qemu_wall_ms": timing.get("qemu_wall_ms"),
        "qemu_rc": timing.get("qemu_rc"),
    }


def main():
    parser = argparse.ArgumentParser()
    parser.add_argument("--results", default="results/local-1")
    args = parser.parse_args()
    results = Path(args.results)
    errors = []
    summary = {}
    trace = verify_trace(results, errors)
    if trace:
        summary["trace"] = trace
    regression = verify_regression(results, errors)
    if regression:
        summary["regression"] = regression
    if trace is None and regression is None:
        errors.append("no trace or regression logs found")

    (results / "verified-summary.json").write_text(
        json.dumps(summary, ensure_ascii=False, indent=2) + "\n", encoding="utf-8"
    )
    if errors:
        for error in errors:
            print(f"XO014 VERIFY FAIL: {error}")
        return 1
    print(
        "XO014 VERIFY OK: "
        f"events={summary.get('trace', {}).get('events')} "
        f"init/sh/probe=observed "
        f"usertests={summary.get('regression', {}).get('ok')}/75"
    )
    return 0


if __name__ == "__main__":
    raise SystemExit(main())
