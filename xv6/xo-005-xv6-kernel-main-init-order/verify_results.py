#!/usr/bin/env python3
"""Verify the captured xv6 initialization-order experiment."""

from pathlib import Path
import re
import sys

OUT = Path(sys.argv[1]) if len(sys.argv) > 1 else Path("results")
EXPECTED_COMMIT = "fa2ddcb7ca87a77af579380a6eafd5aff163b44f"
EXPECTED_ORDER = [
    "consoleinit",
    "printkinit",
    "kinit",
    "kvminit",
    "kvminithart",
    "procinit",
    "trapinit",
    "trapinithart",
    "plicinit",
    "plicinithart",
    "binit",
    "iinit",
    "fileinit",
    "virtio_disk_init",
    "userinit",
    "scheduler",
]
checks = []


def check(name, condition):
    checks.append((name, bool(condition)))


def read(name):
    return (OUT / name).read_text()


check("pinned xv6 commit", read("commit.txt").strip() == EXPECTED_COMMIT)
check("upstream tree unchanged before and after",
      read("upstream-before.diff") == ""
      and read("upstream-after.diff") == ""
      and read("upstream-status-before.txt") == ""
      and read("upstream-status-after.txt") == "")

baseline = read("baseline-boot.log")
check("baseline reaches shell and reads README",
      "xv6 kernel is booting" in baseline
      and "init: starting sh" in baseline
      and "README" in baseline
      and "timeout_rc=124" in baseline)

trace = read("init-order.raw.log")
observed = re.findall(r"^INIT ([a-z_]+)$", trace, re.M)
check("GDB records the expected complete init order", observed == EXPECTED_ORDER)

failure = read("failure-boot.log")
check("reordered kernel prints banner but does not reach shell",
      "xv6 kernel is booting" in failure
      and "init: starting sh" not in failure
      and "panic" not in failure.lower()
      and "timeout_rc=124" in failure)

state = read("failure-state.raw.log")
nil = r"(?:0x0|\(nil\))"
check("allocator freelist is empty at kvminit",
      re.search(rf"AT kvminit: kmem\.freelist={nil}(?:\s|$)", state) is not None)
check("first allocation returns zero before memset",
      re.search(rf"AFTER first kalloc: kpgtbl={nil}(?:\s|$)", state) is not None
      and re.search(rf"kmem\.freelist={nil}(?:\s|$)", state) is not None)
check("paging and trap vector are both uninstalled",
      re.search(r"BEFORE memset: stvec=0 satp=0\b", state) is not None)

first_fault = read("failure-qemu-int-excerpt.log").splitlines()
check("first exception is a store fault at address zero",
      len(first_fault) >= 2
      and "cause:0000000000000007" in first_fault[0]
      and "tval:0x0000000000000000" in first_fault[0])
check("fault is followed by instruction fetch from zero",
      "cause:0000000000000001" in first_fault[1]
      and "epc:0x0000000000000000" in first_fault[1])

address = read("failure-fault-address.log")
check("faulting PC maps to memset in string.c",
      "memset" in address and "kernel/string.c:9" in address)

patch = read("reordered-main.diff")
check("patch only swaps kinit and kvminit",
      "diff --git a/kernel/main.c b/kernel/main.c" in patch
      and len(re.findall(r"^[+-][^+-]", patch, re.M)) == 2
      and "-    kinit();" in patch
      and "+    kinit();" in patch
      and "\n     kvminit();" in patch
      and "-    kvminit();" not in patch
      and "+    kvminit();" not in patch)

for name, passed in checks:
    print(f"{'PASS' if passed else 'FAIL'}  {name}")

failed = [name for name, passed in checks if not passed]
if failed:
    raise SystemExit(f"{len(failed)} of {len(checks)} checks failed")
print(f"ALL {len(checks)} CHECKS PASSED")
