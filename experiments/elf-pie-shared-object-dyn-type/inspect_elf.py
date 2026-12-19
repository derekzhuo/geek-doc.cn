#!/usr/bin/env python3
"""Statically inspect the three linked ELF samples and assert their differences."""

from __future__ import annotations

import hashlib
import re
import subprocess
import sys
from collections import Counter
from pathlib import Path

ROOT = Path(__file__).resolve().parent
CHECKS = 0


def check(condition: bool, message: str) -> None:
    global CHECKS
    if not condition:
        raise AssertionError(message)
    CHECKS += 1
    print(f"PASS {CHECKS:02d} {message}")


def run_readelf(sample: str, option: str) -> str:
    command = ["readelf", option, "-W", sample]
    print(f"\n$ {' '.join(command)}")
    result = subprocess.run(
        command,
        cwd=ROOT,
        text=True,
        stdout=subprocess.PIPE,
        stderr=subprocess.PIPE,
        check=True,
    )
    print(result.stdout, end="")
    if result.stderr:
        print(result.stderr, end="", file=sys.stderr)
    return result.stdout


def parse_symbols(output: str) -> dict[str, dict[str, dict[str, str]]]:
    tables: dict[str, dict[str, dict[str, str]]] = {}
    current: str | None = None

    for line in output.splitlines():
        heading = re.search(r"Symbol table '([^']+)'", line)
        if heading:
            current = heading.group(1)
            tables[current] = {}
            continue

        if current is None or not re.match(r"^\s*\d+:", line):
            continue

        fields = line.split()
        if len(fields) < 8:
            continue

        name = " ".join(fields[7:])
        tables[current][name] = {
            "type": fields[3],
            "bind": fields[4],
            "ndx": fields[6],
            "value": fields[1],
        }

    return tables


def main() -> None:
    samples = ("no-pie", "pie", "libsample.so")
    raw: dict[str, dict[str, str]] = {}

    print("All samples are only read by readelf; none of them is executed.")

    for sample in samples:
        path = ROOT / sample
        digest = hashlib.sha256(path.read_bytes()).hexdigest()
        print(f"\nSHA-256 {sample} {digest}")

        raw[sample] = {
            "header": run_readelf(sample, "-h"),
            "segments": run_readelf(sample, "-l"),
            "dynamic": run_readelf(sample, "-d"),
            "symbols": run_readelf(sample, "-s"),
            "relocations": run_readelf(sample, "-r"),
        }

    facts: dict[str, dict[str, object]] = {}

    for sample in samples:
        header = raw[sample]["header"]
        segments = raw[sample]["segments"]
        dynamic = raw[sample]["dynamic"]
        symbols = parse_symbols(raw[sample]["symbols"])
        relocations = raw[sample]["relocations"]

        elf_type_match = re.search(r"^\s*Type:\s+(\S+)", header, re.MULTILINE)
        entry_match = re.search(
            r"Entry point address:\s+(0x[0-9a-fA-F]+)", header
        )
        assert elf_type_match and entry_match
        elf_type = elf_type_match.group(1)
        entry = int(entry_match.group(1), 16)
        interp_match = re.search(
            r"Requesting program interpreter:\s*([^\]]+)\]", segments
        )
        tags = set(re.findall(r"^\s*0x[0-9a-f]+\s+\(([A-Z0-9_]+)\)", dynamic, re.M))
        needed = re.findall(r"\(NEEDED\).*?\[([^]]+)\]", dynamic)
        soname_match = re.search(r"\(SONAME\).*?\[([^]]+)\]", dynamic)

        dynsym = symbols.get(".dynsym", {})
        symtab = symbols.get(".symtab", {})
        relocation_types = Counter(
            re.findall(r"\b(R_(?:X86_64|AARCH64|RISCV)_[A-Z0-9_]+)\b", relocations)
        )

        facts[sample] = {
            "type": elf_type,
            "entry": entry,
            "interp": interp_match.group(1) if interp_match else None,
            "tags": tags,
            "needed": needed,
            "soname": soname_match.group(1) if soname_match else None,
            "dynsym": dynsym,
            "symtab": symtab,
            "relocations": relocation_types,
        }

        print(f"\nSUMMARY {sample}")
        print(f"  type={elf_type} entry={entry_match.group(1)}")
        print(f"  interp={facts[sample]['interp']}")
        print(f"  needed={needed} soname={facts[sample]['soname']} "
              f"debug={'DEBUG' in tags}")
        print(f"  relocation_types={dict(sorted(relocation_types.items()))}")

    no_pie = facts["no-pie"]
    pie = facts["pie"]
    shared = facts["libsample.so"]

    check(no_pie["type"] == "EXEC", "-no-pie is ET_EXEC")
    check(pie["type"] == "DYN", "PIE is ET_DYN")
    check(shared["type"] == "DYN", "shared object is ET_DYN")

    for name in ("no-pie", "pie"):
        item = facts[name]
        check(item["entry"] != 0, f"{name} has a nonzero entry in this sample")
        check(item["interp"] is not None, f"{name} has PT_INTERP in this sample")
        check("DEBUG" in item["tags"], f"{name} has DT_DEBUG in this sample")
        check(item["soname"] is None, f"{name} has no DT_SONAME")
        check("libsample.so" in item["needed"], f"{name} records libsample.so as NEEDED")
        check("libc.so.6" in item["needed"], f"{name} records libc.so.6 as NEEDED")
        check("main" in item["symtab"], f"{name} has main in .symtab")
        check("_start" in item["symtab"], f"{name} has _start in .symtab")
        sample_add = item["dynsym"].get("sample_add")
        check(sample_add is not None and sample_add["ndx"] == "UND",
              f"{name} imports sample_add as an undefined dynamic symbol")
        check("sample_add" in raw[name]["relocations"],
              f"{name} has a relocation naming sample_add")

    check(shared["entry"] == 0, "shared object entry is zero in this sample")
    check(shared["interp"] is None, "ordinary shared object has no PT_INTERP")
    check("DEBUG" not in shared["tags"], "shared object has no DT_DEBUG in this sample")
    check(shared["soname"] == "libsample.so", "shared object carries DT_SONAME")
    exported_add = shared["dynsym"].get("sample_add")
    check(exported_add is not None and exported_add["ndx"] != "UND"
          and exported_add["type"] == "FUNC" and exported_add["bind"] == "GLOBAL",
          "shared object defines and exports sample_add in .dynsym")
    check("main" not in shared["symtab"], "shared library has no main in this sample")
    check("sample_add" not in raw["libsample.so"]["relocations"],
          "shared object does not relocate an imported sample_add")
    check(bool(pie["relocations"]) and bool(shared["relocations"]),
          "both PIE and shared object contain dynamic relocation records")

    print(f"\nALL ASSERTIONS PASSED: {CHECKS}")
    print("Scope: these are properties of the recorded x86-64 GCC/GNU ld build, "
          "not universal requirements for every ELF producer.")


if __name__ == "__main__":
    main()
