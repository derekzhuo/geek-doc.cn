#!/usr/bin/env python3
"""Verify the kernel mapping census and the complete usertests run."""

import argparse
import json
import re
from pathlib import Path

ANSI_ESCAPE = re.compile(r"\x1b\[[0-?]*[ -/]*[@-~]")
TEST_START = re.compile(r"^test ([A-Za-z0-9_]+):(.*)$")
PAGE = 4096
KERNBASE = 0x80000000
PHYSTOP = KERNBASE + 128 * 1024 * 1024
MAXVA = 1 << 38
TRAMPOLINE = MAXVA - PAGE
TRAPFRAME = TRAMPOLINE - PAGE
NPROC = 64


def clean_log(path):
    text = path.read_text(encoding="utf-8", errors="replace")
    return ANSI_ESCAPE.sub("", text).replace("\r\n", "\n").replace("\r", "\n")


def hex_value(text, key):
    match = re.search(rf"\b{key}=([0-9a-f]+)", text)
    if not match:
        raise ValueError(f"missing {key}")
    return int(match.group(1), 16)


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

    cfg_match = re.search(r"XO013 CFG (.*)", text)
    if not cfg_match:
        errors.append("missing XO013 CFG")
        return None
    cfg_text = cfg_match.group(1)
    try:
        cfg = {
            key: hex_value(cfg_text, key)
            for key in (
                "KERNBASE", "PHYSTOP", "MAXVA", "TRAMPOLINE",
                "TRAPFRAME", "etext", "trampoline_pa",
            )
        }
        cfg["NPROC"] = int(re.search(r"\bNPROC=(\d+)", cfg_text).group(1))
        root = hex_value(text, "ROOT pa")
    except (AttributeError, ValueError) as exc:
        errors.append(f"invalid CFG/ROOT: {exc}")
        return None

    expected_cfg = {
        "KERNBASE": KERNBASE,
        "PHYSTOP": PHYSTOP,
        "MAXVA": MAXVA,
        "TRAMPOLINE": TRAMPOLINE,
        "TRAPFRAME": TRAPFRAME,
        "NPROC": NPROC,
    }
    for key, expected in expected_cfg.items():
        if cfg[key] != expected:
            errors.append(f"{key}={cfg[key]:#x}, expected {expected:#x}")

    map_pattern = re.compile(
        r"XO013 MAP va=([0-9a-f]+)-([0-9a-f]+) "
        r"pa=([0-9a-f]+)-([0-9a-f]+) pages=([0-9a-f]+) "
        r"flags=([0-9a-f]+) V=(\d) R=(\d) W=(\d) X=(\d) U=(\d)"
    )
    mappings = []
    for match in map_pattern.finditer(text):
        va0, va1, pa0, pa1, pages, flags, v, r, w, x, u = match.groups()
        item = {
            "va0": int(va0, 16), "va1": int(va1, 16),
            "pa0": int(pa0, 16), "pa1": int(pa1, 16),
            "pages": int(pages, 16), "flags": int(flags, 16),
            "V": int(v), "R": int(r), "W": int(w),
            "X": int(x), "U": int(u),
        }
        mappings.append(item)
        size = item["va1"] - item["va0"]
        if size <= 0 or size != item["pa1"] - item["pa0"]:
            errors.append(f"non-positive or unequal VA/PA span: {item}")
        if size != item["pages"] * PAGE:
            errors.append(f"page count mismatch for {item['va0']:#x}")
        if any(value & (PAGE - 1) for value in (item["va0"], item["va1"], item["pa0"], item["pa1"])):
            errors.append(f"unaligned mapping boundary: {item}")
        if item["V"] != 1 or item["U"] != 0:
            errors.append(f"kernel mapping lacks V or unexpectedly has U: {item}")
        expected_flags = (
            (item["V"] & 1) | ((item["R"] & 1) << 1)
            | ((item["W"] & 1) << 2) | ((item["X"] & 1) << 3)
            | ((item["U"] & 1) << 4)
        )
        if item["flags"] & 0x1F != expected_flags:
            errors.append(f"decoded permission bits differ from flags: {item}")

    by_start = {item["va0"]: item for item in mappings}
    if len(by_start) != len(mappings):
        errors.append("duplicate mapping start addresses")

    def expect_range(name, va0, va1, pa0, read, write, execute):
        item = by_start.get(va0)
        if item is None:
            errors.append(f"missing {name} at {va0:#x}")
            return None
        if item["va1"] != va1 or item["pa0"] != pa0 or item["pa1"] != pa0 + (va1 - va0):
            errors.append(f"{name} has wrong VA/PA range: {item}")
        if (item["R"], item["W"], item["X"]) != (read, write, execute):
            errors.append(f"{name} has wrong RWX: {item}")
        return item

    devices = expect_range(
        "merged PLIC+UART0+VIRTIO0", 0x0C000000, 0x10002000,
        0x0C000000, 1, 1, 0,
    )
    for name, start, end in (
        ("PLIC", 0x0C000000, 0x10000000),
        ("UART0", 0x10000000, 0x10001000),
        ("VIRTIO0", 0x10001000, 0x10002000),
    ):
        if devices and not (
            devices["va0"] <= start and devices["va1"] >= end
            and devices["pa0"] <= start and devices["pa1"] >= end
        ):
            errors.append(f"merged device range does not cover {name}")
    expect_range("kernel text", KERNBASE, cfg["etext"], KERNBASE, 1, 0, 1)
    expect_range(
        "kernel data/RAM", cfg["etext"], PHYSTOP, cfg["etext"], 1, 1, 0
    )
    tramp = expect_range(
        "trampoline", TRAMPOLINE, TRAMPOLINE + PAGE,
        cfg["trampoline_pa"], 1, 0, 1,
    )
    if tramp and tramp["pa0"] == TRAMPOLINE:
        errors.append("trampoline unexpectedly claims an identity-mapped PA")

    stack_items = [item for item in mappings if item["va0"] < TRAMPOLINE and item["va0"] >= TRAMPOLINE - NPROC * 2 * PAGE]
    expected_stack_vas = {TRAMPOLINE - (i + 1) * 2 * PAGE for i in range(NPROC)}
    if {item["va0"] for item in stack_items} != expected_stack_vas:
        errors.append("kernel stack VA set differs from KSTACK(i)")
    if len(stack_items) != NPROC:
        errors.append(f"expected {NPROC} stack mappings, found {len(stack_items)}")
    if len({item["pa0"] for item in stack_items}) != len(stack_items):
        errors.append("kernel stack physical pages are not unique")
    for item in stack_items:
        if item["va1"] - item["va0"] != PAGE or item["pages"] != 1:
            errors.append(f"kernel stack is not one page: {item}")
        if (item["R"], item["W"], item["X"], item["U"]) != (1, 1, 0, 0):
            errors.append(f"kernel stack has wrong permissions: {item}")

    non_stack = [item for item in mappings if item not in stack_items]
    if len(non_stack) != 4:
        errors.append(f"expected four non-stack ranges, found {len(non_stack)}")

    summary = re.search(
        r"XO013 MAP_SUMMARY l2_entries=([0-9a-f]+) l1_entries=([0-9a-f]+) "
        r"leaves=([0-9a-f]+) ranges=([0-9a-f]+)", text
    )
    if not summary:
        errors.append("missing MAP_SUMMARY")
    else:
        l2, l1, leaves, ranges = (int(value, 16) for value in summary.groups())
        if (l2, l1) != (3, 98):
            errors.append(f"unexpected valid intermediate entry counts L2={l2} L1={l1}")
        if leaves != sum(item["pages"] for item in mappings):
            errors.append("leaf count differs from merged MAP page sum")
        if ranges != len(mappings):
            errors.append("range count differs from MAP lines")

    stack_summary = re.search(
        r"XO013 STACK_SUMMARY nproc=64 valid=([0-9a-f]+) rw=([0-9a-f]+) "
        r"no_u=([0-9a-f]+) no_x=([0-9a-f]+) guard_checks=([0-9a-f]+) "
        r"guard_invalid=([0-9a-f]+)", text
    )
    if not stack_summary:
        errors.append("missing STACK_SUMMARY")
    else:
        values = [int(value, 16) for value in stack_summary.groups()]
        if values != [0x40, 0x40, 0x40, 0x40, 0x80, 0x80]:
            errors.append(f"unexpected stack/guard summary: {values}")

    for name, va in (("CLINT_BASE", 0x02000000), ("TRAPFRAME", TRAPFRAME)):
        match = re.search(rf"XO013 ABSENT name={name} va=([0-9a-f]+) pte=([0-9a-f]+)", text)
        if not match:
            errors.append(f"missing ABSENT {name}")
        elif int(match.group(1), 16) != va or int(match.group(2), 16) & 1:
            errors.append(f"{name} is mapped or has wrong VA")

    satp_values = [int(value, 16) for value in re.findall(r"XO013 SATP value=([0-9a-f]+)", text)]
    expected_satp = (8 << 60) | (root >> 12)
    if satp_values != [expected_satp]:
        errors.append(f"SATP values {satp_values!r}, expected [{expected_satp:#x}]")

    return {
        "root_pa": f"{root:#x}",
        "etext": f"{cfg['etext']:#x}",
        "trampoline_pa": f"{cfg['trampoline_pa']:#x}",
        "mapping_ranges": len(mappings),
        "mapped_pages": sum(item["pages"] for item in mappings),
        "stack_mappings": len(stack_items),
        "satp": f"{expected_satp:#x}",
        "mappings": mappings,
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
        errors.append(
            f"expected 75/75 OK, got ok={ok} failed={failed} unfinished={unfinished}"
        )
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
    parser.add_argument("--results", default="results")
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

    (results / "verified-summary.json").write_text(
        json.dumps(summary, ensure_ascii=False, indent=2) + "\n", encoding="utf-8"
    )
    if errors:
        for error in errors:
            print(f"XO013 VERIFY FAIL: {error}")
        return 1
    print(
        "XO013 VERIFY OK: "
        f"ranges={summary.get('trace', {}).get('mapping_ranges')} "
        f"pages={summary.get('trace', {}).get('mapped_pages')} "
        f"usertests={summary.get('regression', {}).get('ok')}/75"
    )
    return 0


if __name__ == "__main__":
    raise SystemExit(main())
