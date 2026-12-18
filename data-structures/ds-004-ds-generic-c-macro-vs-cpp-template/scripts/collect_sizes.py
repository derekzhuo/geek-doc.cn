#!/usr/bin/env python3
"""Collect file, .text, and defined text-symbol sizes without parsing stripped size as code size."""

import csv
from pathlib import Path
import re
import subprocess

ROOT = Path(__file__).resolve().parents[1]
RESULTS = ROOT / "results"
SYMBOLS = RESULTS / "symbols"
SCENARIOS = {"single": 1, "multi": 3}
IMPLS = ("macro", "void", "template")


def text_sections(path: Path):
    """Return plain .text and the sum of .text plus .text.* function sections."""
    output = subprocess.check_output(["size", "-A", str(path)], text=True)
    base = 0
    total = 0
    found = False
    for line in output.splitlines():
        fields = line.split()
        if not fields:
            continue
        name = fields[0]
        if name == ".text" or name.startswith(".text."):
            size = int(fields[1])
            total += size
            found = True
            if name == ".text":
                base = size
    if not found:
        raise RuntimeError(f".text sections not found for {path}")
    return base, total


def symbol_sizes(path: Path):
    output = subprocess.check_output(
        ["nm", "-S", "--defined-only", str(path)], text=True
    )
    total = 0
    count = 0
    for line in output.splitlines():
        fields = line.split()
        if len(fields) >= 4 and re.fullmatch(r"[0-9a-fA-F]+", fields[1]):
            kind = fields[2]
            size = int(fields[1], 16)
        elif len(fields) == 3:
            kind = fields[1]
            size = 0
        else:
            continue
        if kind in {"t", "T", "w", "W"}:
            total += size
            count += 1
    demangled = subprocess.check_output(
        ["nm", "-S", "-C", "--defined-only", str(path)], text=True
    )
    return total, count, demangled


def main():
    SYMBOLS.mkdir(parents=True, exist_ok=True)
    rows = []
    log_lines = []

    for scenario, type_count in SCENARIOS.items():
        for impl in IMPLS:
            obj = ROOT / "build" / scenario / f"{impl}_stack.o"
            file_bytes = obj.stat().st_size
            text_base_bytes, text_bytes = text_sections(obj)
            symbol_bytes, symbol_count, symbols = symbol_sizes(obj)
            (SYMBOLS / f"{scenario}-{impl}.txt").write_text(symbols)
            rows.append({
                "kind": "implementation_object",
                "scenario": scenario,
                "type_count": type_count,
                "impl": impl,
                "artifact": str(obj.relative_to(ROOT)),
                "file_bytes": file_bytes,
                "stripped_file_bytes": "",
                "text_base_bytes": text_base_bytes,
                "text_bytes": text_bytes,
                "text_symbol_bytes": symbol_bytes,
                "text_symbol_count": symbol_count,
            })
            line = (
                f"SIZE kind=object scenario={scenario} impl={impl} "
                f"file_bytes={file_bytes} text_base_bytes={text_base_bytes} "
                f"text_bytes={text_bytes} "
                f"symbol_text_bytes={symbol_bytes} symbols={symbol_count}"
            )
            print(line)
            log_lines.append(line)

            exe = ROOT / "build" / scenario / f"bench-{impl}"
            stripped = ROOT / "build" / scenario / f"bench-{impl}.stripped"
            subprocess.run(["strip", "-o", str(stripped), str(exe)], check=True)
            exe_text_base, exe_text = text_sections(exe)
            rows.append({
                "kind": "benchmark_executable",
                "scenario": scenario,
                "type_count": type_count,
                "impl": impl,
                "artifact": str(exe.relative_to(ROOT)),
                "file_bytes": exe.stat().st_size,
                "stripped_file_bytes": stripped.stat().st_size,
                "text_base_bytes": exe_text_base,
                "text_bytes": exe_text,
                "text_symbol_bytes": "",
                "text_symbol_count": "",
            })
            line = (
                f"SIZE kind=executable scenario={scenario} impl={impl} "
                f"file_bytes={exe.stat().st_size} "
                f"stripped_file_bytes={stripped.stat().st_size} "
                f"text_base_bytes={exe_text_base} text_bytes={exe_text}"
            )
            print(line)
            log_lines.append(line)

    fields = [
        "kind", "scenario", "type_count", "impl", "artifact", "file_bytes",
        "stripped_file_bytes", "text_base_bytes", "text_bytes",
        "text_symbol_bytes", "text_symbol_count",
    ]
    with (RESULTS / "sizes.csv").open("w", newline="") as handle:
        writer = csv.DictWriter(handle, fieldnames=fields)
        writer.writeheader()
        writer.writerows(rows)
    (RESULTS / "sizes.log").write_text("\n".join(log_lines) + "\n")


if __name__ == "__main__":
    main()
