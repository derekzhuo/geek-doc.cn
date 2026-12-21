#!/usr/bin/env python3
"""Parse GNU readelf section tables and validate the debug-section experiment."""

from __future__ import annotations

import csv
import re
import sys
from pathlib import Path

PROFILES = ["g0", "g1", "g2", "g3", "g2-dwarf4", "g2-zlib", "o2-dwarf5", "o2-dwarf4"]
STRIPPED = ["strip-debug", "strip-all", "separated", "app-g2.debug"]
SAMPLES = PROFILES + STRIPPED
DEBUG_PREFIXES = (".debug_", ".zdebug_")

checks: list[tuple[bool, str]] = []


def check(condition: bool, description: str) -> None:
    checks.append((bool(condition), description))


def binary_name(sample: str) -> str:
    if sample in PROFILES:
        return f"app-{sample}"
    return sample


def parse_sections(text: str) -> dict[str, dict[str, object]]:
    sections: dict[str, dict[str, object]] = {}
    for line in text.splitlines():
        match = re.match(r"^\s*\[\s*(\d+)\]\s+(.*)$", line)
        if not match:
            continue
        fields = match.group(2).split()
        if len(fields) < 7:
            continue
        name, section_type = fields[0], fields[1]
        address, offset, size, entry_size = fields[2:6]
        tail = fields[6:]
        if tail and not re.fullmatch(r"\d+", tail[0]):
            flags = tail[0]
            tail = tail[1:]
        else:
            flags = ""
        link = tail[0] if len(tail) > 0 else ""
        info = tail[1] if len(tail) > 1 else ""
        alignment = tail[2] if len(tail) > 2 else ""
        sections[name] = {
            "index": int(match.group(1)),
            "name": name,
            "type": section_type,
            "address": int(address, 16),
            "offset": int(offset, 16),
            "size": int(size, 16),
            "entry_size": int(entry_size, 16),
            "flags": flags,
            "link": link,
            "info": info,
            "alignment": alignment,
        }
    return sections


def main() -> int:
    build = Path(sys.argv[1])
    readelf_dir = Path(sys.argv[2])
    results = Path(sys.argv[3])
    results.mkdir(parents=True, exist_ok=True)

    tables: dict[str, dict[str, dict[str, object]]] = {}
    file_sizes: dict[str, int] = {}
    all_rows: list[dict[str, object]] = []

    for sample in SAMPLES:
        section_path = readelf_dir / f"{sample}.sections.txt"
        text = section_path.read_text(encoding="utf-8")
        sections = parse_sections(text)
        check(bool(sections), f"{sample}: parsed section table")
        tables[sample] = sections
        file_sizes[sample] = (build / binary_name(sample)).stat().st_size
        for section in sections.values():
            row = {"sample": sample, "file_size": file_sizes[sample]}
            row.update(section)
            row["compressed"] = "C" in str(section["flags"])
            all_rows.append(row)

    with (results / "sections.csv").open("w", encoding="utf-8", newline="") as handle:
        fields = [
            "sample", "file_size", "index", "name", "type", "address", "offset",
            "size", "entry_size", "flags", "link", "info", "alignment", "compressed",
        ]
        writer = csv.DictWriter(handle, fieldnames=fields)
        writer.writeheader()
        writer.writerows(all_rows)

    def size(sample: str, section: str) -> int:
        item = tables[sample].get(section)
        return int(item["size"]) if item else 0

    def debug_total(sample: str) -> int:
        return sum(
            int(section["size"])
            for name, section in tables[sample].items()
            if name.startswith(DEBUG_PREFIXES)
        )

    def dump(sample: str, suffix: str) -> str:
        return (readelf_dir / f"{sample}.{suffix}.txt").read_text(encoding="utf-8")

    check(not any(name.startswith(DEBUG_PREFIXES) for name in tables["g0"]),
          "g0: no .debug_* or .zdebug_* sections")
    check(".symtab" in tables["g0"], "g0: ordinary .symtab remains")

    for level in ("g1", "g2", "g3"):
        for section in (".debug_info", ".debug_abbrev", ".debug_aranges",
                        ".debug_line", ".debug_str", ".debug_line_str"):
            check(size(level, section) > 0, f"{level}: non-empty {section}")

    g1_info = dump("g1", "info")
    check("DW_TAG_variable" not in g1_info, "g1: no DW_TAG_variable DIE in this sample")
    check("DW_TAG_formal_parameter" not in g1_info,
          "g1: no DW_TAG_formal_parameter DIE in this sample")
    check("DW_TAG_subprogram" in g1_info, "g1: subprogram information remains")

    g2_info = dump("g2", "info")
    for tag in ("DW_TAG_variable", "DW_TAG_formal_parameter"):
        check(tag in g2_info, f"g2: {tag} present")
    for name in ("input", "values", "total", "result", "value", "doubled"):
        check(re.search(rf"DW_AT_name\s*:.*\b{re.escape(name)}\b", g2_info) is not None,
              f"g2: debug_info records source name {name}")

    line_counts: dict[str, int] = {}
    for level in ("g0", "g1", "g2", "g3"):
        decoded = dump(level, "decodedline")
        count = len(re.findall(r"sample\.c\s+\d+\s+0x[0-9a-f]+", decoded))
        line_counts[level] = count
        if level == "g0":
            check(count == 0, "g0: no decoded sample.c line rows")
        else:
            check(count >= 8, f"{level}: decoded line table maps sample.c rows ({count})")

    check(".debug_macro" not in tables["g2"], "g2: no .debug_macro section")
    check(size("g3", ".debug_macro") > 0, "g3: non-empty .debug_macro")
    g3_macro = dump("g3", "macro")
    for macro in ("SAMPLE_SCALE", "SAMPLE_LABEL", "SAMPLE_ADD"):
        check(macro in g3_macro, f"g3: macro dump contains {macro}")

    for sample, version in (("g2", 5), ("g3", 5), ("g2-zlib", 5), ("g2-dwarf4", 4)):
        info = dump(sample, "info")
        check(re.search(rf"Version:\s*{version}\b", info) is not None,
              f"{sample}: DWARF version {version} in CU header")

    check(size("o2-dwarf5", ".debug_loclists") > 0,
          "O2 DWARF5: .debug_loclists present")
    check(size("o2-dwarf5", ".debug_rnglists") > 0,
          "O2 DWARF5: .debug_rnglists present")
    check(size("o2-dwarf4", ".debug_loc") > 0,
          "O2 DWARF4: .debug_loc present")
    check(size("o2-dwarf4", ".debug_ranges") > 0,
          "O2 DWARF4: .debug_ranges present")
    check(".debug_loclists" not in tables["o2-dwarf4"],
          "O2 DWARF4: no .debug_loclists in this sample")
    check(".debug_rnglists" not in tables["o2-dwarf4"],
          "O2 DWARF4: no .debug_rnglists in this sample")

    check("C" in str(tables["g2-zlib"][".debug_info"]["flags"]),
          "g2-zlib: .debug_info has SHF_COMPRESSED flag C")
    check("C" not in str(tables["g2"][".debug_info"]["flags"]),
          "g2: .debug_info is not compressed")
    check("C" in str(tables["g2-zlib"][".debug_str"]["flags"]),
          "g2-zlib: .debug_str has SHF_COMPRESSED flag C")
    check("DW_AT_name" in dump("g2-zlib", "info"),
          "g2-zlib: readelf can parse compressed debug_info")

    for sample in ("strip-debug", "strip-all", "separated"):
        check(not any(name.startswith(DEBUG_PREFIXES) for name in tables[sample]),
              f"{sample}: debug sections removed")
    check(".symtab" in tables["strip-debug"],
          "strip --strip-debug: ordinary .symtab retained")
    check(".symtab" not in tables["strip-all"], "strip: .symtab removed")
    check(".dynsym" in tables["strip-all"], "strip: dynamic .dynsym retained")
    check(size("app-g2.debug", ".debug_info") > 0,
          "only-keep-debug: .debug_info retained in separate file")
    check(size("separated", ".gnu_debuglink") > 0,
          "separated: .gnu_debuglink present after adding link")

    check(file_sizes["g1"] > file_sizes["g0"], "file size: g1 > g0")
    check(file_sizes["g2"] > file_sizes["g1"], "file size: g2 > g1")
    check(file_sizes["g3"] > file_sizes["g2"], "file size: g3 > g2")
    check(debug_total("g2") > debug_total("g1"), "debug bytes: g2 > g1")
    check(debug_total("g3") > debug_total("g2"), "debug bytes: g3 > g2")
    check(file_sizes["strip-all"] < file_sizes["g2"], "strip: file shrinks")
    text_sizes = {size(level, ".text") for level in ("g0", "g1", "g2", "g3")}
    check(len(text_sizes) == 1, "g0-g3: .text sizes identical in this unoptimized sample")

    columns = [
        ("file", None),
        ("debug_total", None),
        ("info", ".debug_info"),
        ("abbrev", ".debug_abbrev"),
        ("aranges", ".debug_aranges"),
        ("line", ".debug_line"),
        ("str", ".debug_str"),
        ("line_str", ".debug_line_str"),
        ("macro", ".debug_macro"),
        ("loclists", ".debug_loclists"),
        ("rnglists", ".debug_rnglists"),
        ("loc", ".debug_loc"),
        ("ranges", ".debug_ranges"),
    ]
    lines = [
        "ELF debug section inventory (sizes in bytes; debug_total sums .debug_*/.zdebug_*)",
        "sample      file_size  " + "  ".join(f"{label:>11}" for label, _ in columns[1:]),
    ]
    inventory_rows: list[dict[str, object]] = []
    for sample in SAMPLES:
        values = {
            "sample": sample,
            "file_size": file_sizes[sample],
            "debug_total": debug_total(sample),
        }
        for label, section in columns[2:]:
            values[label] = size(sample, section) if section else 0
        inventory_rows.append(values)
        lines.append(
            f"{sample:<11} {file_sizes[sample]:>9}  "
            + "  ".join(f"{int(values[label]):>11}" for label, _ in columns[1:])
        )

    with (results / "inventory.csv").open("w", encoding="utf-8", newline="") as handle:
        fieldnames = ["sample", "file_size", "debug_total"] + [label for label, _ in columns[2:]]
        writer = csv.DictWriter(handle, fieldnames=fieldnames)
        writer.writeheader()
        writer.writerows(inventory_rows)

    lines.append("")
    lines.append("Compact key metrics:")
    for sample in ("g0", "g1", "g2", "g3", "g2-zlib"):
        lines.append(
            f"KEY {sample} file={file_sizes[sample]} debug={debug_total(sample)} "
            f"info={size(sample, '.debug_info')} line={size(sample, '.debug_line')} "
            f"str={size(sample, '.debug_str')} macro={size(sample, '.debug_macro')}"
        )
    for sample in ("strip-debug", "strip-all", "separated", "app-g2.debug"):
        symtab_size = size(sample, ".symtab")
        link_size = size(sample, ".gnu_debuglink")
        lines.append(
            f"KEY {sample} file={file_sizes[sample]} debug={debug_total(sample)} "
            f"symtab={symtab_size if symtab_size else 'no'} debuglink={link_size if link_size else 'no'}"
        )

    lines.append("")
    lines.append("Decoded line-table rows matching sample.c: " + repr(line_counts))
    lines.append("")
    lines.append("Strip / separation status:")
    for sample in STRIPPED:
        flags = []
        for section in (".debug_info", ".debug_line", ".symtab", ".dynsym", ".gnu_debuglink"):
            item = tables[sample].get(section)
            if item:
                flags.append(f"{section}=yes({item['size']} B,flags={item['flags'] or '-'})")
            else:
                flags.append(f"{section}=no")
        lines.append(f"  {sample}: " + ", ".join(flags))

    passed = sum(1 for ok, _ in checks if ok)
    failed = len(checks) - passed
    lines.append("")
    lines.append(f"assertions: {passed} passed, {failed} failed, {len(checks)} total")
    assertion_lines = [f"{'PASS' if ok else 'FAIL'}  {description}" for ok, description in checks]
    (results / "assertions.txt").write_text("\n".join(assertion_lines) + "\n", encoding="utf-8")
    summary = "\n".join(lines) + "\n"
    (results / "summary.txt").write_text(summary, encoding="utf-8")
    print(summary)
    if failed:
        print("Failed assertions:", file=sys.stderr)
        for ok, description in checks:
            if not ok:
                print(f"  {description}", file=sys.stderr)
        return 1
    return 0


if __name__ == "__main__":
    raise SystemExit(main())
