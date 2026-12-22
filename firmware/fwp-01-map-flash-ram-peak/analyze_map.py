#!/usr/bin/env python3
"""Summarize allocated GNU ld map sections by object, archive, or symbol.

This parser intentionally looks only after "Linker script and memory map",
so discarded input sections are not counted. It recognizes the common
Cortex-M output sections .vectors/.text/.rodata/.data/.bss and treats .data
as both a Flash load image and a RAM runtime image.
"""

import argparse
import json
import os
import re
import sys

HEX_RE = r"0x[0-9a-fA-F]+"
OUTPUT_RE = re.compile(
    r"^(\.[A-Za-z0-9_.$]+|[A-Za-z_][A-Za-z0-9_.$]*)"
    r"\s+(" + HEX_RE + r")\s+(" + HEX_RE + r")"
    r"(?:\s+load address\s+(" + HEX_RE + r"))?\s*$"
)
MEMORY_RE = re.compile(
    r"^([A-Za-z_][A-Za-z0-9_]*)\s+(" + HEX_RE + r")\s+(" + HEX_RE + r")\s+[rwx]+\s*$"
)
INPUT_SAME_LINE_RE = re.compile(
    r"^\s+(\S+)\s+(" + HEX_RE + r")\s+(" + HEX_RE + r")(?:\s+(.+?))?\s*$"
)
INPUT_NEXT_LINE_RE = re.compile(
    r"^\s+(" + HEX_RE + r")\s+(" + HEX_RE + r")(?:\s+(.+?))?\s*$"
)
SECTION_ONLY_RE = re.compile(r"^\s+(\.[A-Za-z0-9_.$]+|\*fill\*|COMMON)\s*$")
LINKER_SYMBOL_RE = re.compile(r"^\s+(" + HEX_RE + r")\s+(_[A-Za-z0-9_]+)\s*=")
PLAIN_SYMBOL_RE = re.compile(r"^\s+(" + HEX_RE + r")\s+([A-Za-z_$.][A-Za-z0-9_.$]*)\s*$")
ARCHIVE_RE = re.compile(r"([^\s()]+)\(([^()]+)\)")


def hex_int(text):
    return int(text, 16)


def basename(path):
    return os.path.basename(path.replace("\\", "/"))


def classify_output(name, vma, regions):
    if name == ".data" or name.startswith(".data.") or name == ".sdata":
        return "data"
    if name in (".bss", ".sbss", "COMMON") or name.startswith((".bss.", ".sbss.")):
        return "bss"
    if name in (".vectors", ".isr_vector") or name.startswith(
        (
            ".text",
            ".rodata",
            ".glue",
            ".init",
            ".fini",
            ".ARM.exidx",
            ".ARM.extab",
            ".vfp",
            ".v4_bx",
            ".iplt",
        )
    ):
        return "flash"

    region = region_for(vma, regions)
    if region == "RAM":
        return "ram_other"
    if region == "FLASH":
        return "flash"
    return "ignore"


def region_for(address, regions):
    for name, info in regions.items():
        if info["origin"] <= address < info["origin"] + info["length"]:
            return name
    return None


def parse_object(text):
    if not text:
        return "<other>", None, None
    text = text.strip()
    archive_match = ARCHIVE_RE.search(text)
    if archive_match:
        archive = basename(archive_match.group(1))
        member = archive_match.group(2)
        return archive + "(" + member + ")", archive, member
    first = text.split()[0]
    if first.endswith(".o"):
        return basename(first), None, None
    if first == "linker":
        return "<linker stubs>", None, None
    return "<other>", None, None


def new_bucket():
    return {"flash": 0, "ram": 0}


def add_bucket(target, flash, ram):
    target["flash"] += flash
    target["ram"] += ram


def parse_map(path):
    with open(path, "r", encoding="utf-8", errors="replace") as handle:
        lines = handle.readlines()

    regions = {}
    in_memory_config = False
    map_started = False
    outputs = []
    current = None
    pending_section = None
    last_record = None
    symbols = {}

    for raw_line in lines:
        line = raw_line.rstrip("\n")

        if line.startswith("Memory Configuration"):
            in_memory_config = True
            continue
        if line.startswith("Linker script and memory map"):
            in_memory_config = False
            map_started = True
            continue
        if not map_started:
            if in_memory_config:
                match = MEMORY_RE.match(line)
                if match:
                    regions[match.group(1)] = {
                        "origin": hex_int(match.group(2)),
                        "length": hex_int(match.group(3)),
                    }
            continue
        if line.startswith("OUTPUT("):
            break

        symbol_match = LINKER_SYMBOL_RE.match(line)
        if symbol_match:
            symbols[symbol_match.group(2)] = hex_int(symbol_match.group(1))

        output_match = OUTPUT_RE.match(line)
        if output_match:
            name = output_match.group(1)
            vma = hex_int(output_match.group(2))
            size = hex_int(output_match.group(3))
            lma = hex_int(output_match.group(4)) if output_match.group(4) else None
            kind = classify_output(name, vma, regions)
            current = {
                "name": name,
                "vma": vma,
                "lma": lma,
                "size": size,
                "kind": kind,
                "records": [],
            }
            outputs.append(current)
            pending_section = None
            last_record = None
            continue

        if current is None or current["kind"] == "ignore":
            continue

        section_only = SECTION_ONLY_RE.match(line)
        if section_only:
            pending_section = section_only.group(1)
            continue

        same_line = INPUT_SAME_LINE_RE.match(line)
        next_line = None
        section_name = None
        rest = None
        size = None
        vma = None

        if same_line:
            first = same_line.group(1)
            if first.startswith(".") or first == "*fill*":
                section_name = first
                vma = hex_int(same_line.group(2))
                size = hex_int(same_line.group(3))
                rest = same_line.group(4)
            else:
                same_line = None

        if not same_line:
            next_line = INPUT_NEXT_LINE_RE.match(line)
            if next_line and pending_section:
                section_name = pending_section
                vma = hex_int(next_line.group(1))
                size = hex_int(next_line.group(2))
                rest = next_line.group(3)

        if section_name is not None and size is not None:
            if section_name == "*fill*":
                object_name, archive, member = "<fill>", None, None
            else:
                object_name, archive, member = parse_object(rest)
            record = {
                "object": object_name,
                "archive": archive,
                "member": member,
                "section": section_name,
                "symbol": None,
                "vma": vma,
                "size": size,
            }
            current["records"].append(record)
            pending_section = None
            last_record = record
            continue

        plain_symbol = PLAIN_SYMBOL_RE.match(line)
        if plain_symbol and last_record is not None and last_record["symbol"] is None:
            last_record["symbol"] = plain_symbol.group(2)

    objects = {}
    archives = {}
    input_sections = {}
    symbol_groups = {}
    output_summary = []
    totals = {
        "flash": 0,
        "ram": 0,
        "data": 0,
        "bss": 0,
        "unlisted_gap": 0,
        "explicit_fill_flash": 0,
        "explicit_fill_ram": 0,
    }
    warnings = []

    for output in outputs:
        kind = output["kind"]
        if kind == "ignore":
            continue
        accounted = sum(record["size"] for record in output["records"])
        if accounted > output["size"]:
            raise ValueError(
                "parsed contributions exceed output section %s: %d > %d"
                % (output["name"], accounted, output["size"])
            )
        residual = output["size"] - accounted
        if residual:
            padding = {
                "object": "<alignment padding>",
                "archive": None,
                "member": None,
                "section": "<padding in %s>" % output["name"],
                "symbol": None,
                "vma": output["vma"] + accounted,
                "size": residual,
            }
            output["records"].append(padding)
            totals["unlisted_gap"] += residual

        flash_size = output["size"] if kind in ("flash", "data") else 0
        ram_size = output["size"] if kind in ("data", "bss", "ram_other") else 0
        totals["flash"] += flash_size
        totals["ram"] += ram_size
        if kind == "data":
            totals["data"] += output["size"]
        if kind == "bss":
            totals["bss"] += output["size"]
        if kind == "ram_other" and output["size"]:
            warnings.append(
                "nonzero unrecognized RAM output section %s; counted as RAM only"
                % output["name"]
            )

        output_summary.append(
            {
                "name": output["name"],
                "kind": kind,
                "vma": output["vma"],
                "lma": output["lma"],
                "size": output["size"],
                "flash": flash_size,
                "ram": ram_size,
            }
        )

        for record in output["records"]:
            flash = record["size"] if kind in ("flash", "data") else 0
            ram = record["size"] if kind in ("data", "bss", "ram_other") else 0

            bucket = objects.setdefault(record["object"], new_bucket())
            add_bucket(bucket, flash, ram)

            archive_key = record["archive"] if record["archive"] else "<direct objects>"
            bucket = archives.setdefault(archive_key, new_bucket())
            add_bucket(bucket, flash, ram)

            section_key = output["name"] + " :: " + record["section"]
            bucket = input_sections.setdefault(section_key, new_bucket())
            add_bucket(bucket, flash, ram)

            symbol_name = record["symbol"] or record["section"]
            symbol_key = record["object"] + " :: " + symbol_name
            bucket = symbol_groups.setdefault(symbol_key, new_bucket())
            add_bucket(bucket, flash, ram)

    fill = objects.get("<fill>", {"flash": 0, "ram": 0})
    totals["explicit_fill_flash"] = fill["flash"]
    totals["explicit_fill_ram"] = fill["ram"]

    if not outputs:
        raise ValueError("no output sections found; is this a GNU ld map?")

    return {
        "map": os.path.basename(path),
        "regions": regions,
        "totals": totals,
        "outputs": output_summary,
        "objects": objects,
        "archives": archives,
        "input_sections": input_sections,
        "symbols": symbol_groups,
        "linker_symbols": symbols,
        "warnings": warnings,
    }


def parse_size_file(path):
    with open(path, "r", encoding="utf-8") as handle:
        data_lines = [line.strip() for line in handle if line.strip()]
    for line in reversed(data_lines):
        fields = line.split()
        if len(fields) >= 4 and all(re.fullmatch(r"\d+", value) for value in fields[:3]):
            return {"text": int(fields[0]), "data": int(fields[1]), "bss": int(fields[2])}
    raise ValueError("could not parse arm-none-eabi-size output: %s" % path)


def check_size_cross_reference(analysis, size_info):
    flash_from_size = size_info["text"] + size_info["data"]
    ram_from_size = size_info["data"] + size_info["bss"]
    if flash_from_size != analysis["totals"]["flash"]:
        raise AssertionError(
            "Flash mismatch: map=%d size=%d"
            % (analysis["totals"]["flash"], flash_from_size)
        )
    if ram_from_size != analysis["totals"]["ram"]:
        raise AssertionError(
            "RAM mismatch: map=%d size=%d" % (analysis["totals"]["ram"], ram_from_size)
        )
    return flash_from_size, ram_from_size


def format_bytes(value):
    return "%d B (%.2f KiB)" % (value, value / 1024.0)


def print_table(title, groups, top, sort_by):
    print("\n%s" % title)
    print("%-52s %12s %12s" % ("item", "Flash B", "RAM B"))
    print("-" * 80)
    rows = []
    for name, bucket in groups.items():
        if bucket["flash"] == 0 and bucket["ram"] == 0:
            continue
        rows.append((name, bucket["flash"], bucket["ram"]))
    rows.sort(key=lambda row: row[1] + row[2] if sort_by == "sum" else row[1], reverse=True)
    for name, flash, ram in rows[:top]:
        display = name if len(name) <= 52 else name[:49] + "..."
        print("%-52s %12d %12d" % (display, flash, ram))


def print_analysis(analysis, group, top):
    totals = analysis["totals"]
    print("map: %s" % analysis["map"])
    for name, region in analysis["regions"].items():
        print(
            "region %-5s origin=0x%08x length=%d B"
            % (name, region["origin"], region["length"])
        )
    print("Flash allocated: %s" % format_bytes(totals["flash"]))
    print(
        "RAM statically allocated: %s (.data=%d, .bss=%d)"
        % (format_bytes(totals["ram"]), totals["data"], totals["bss"])
    )
    print(
        "explicit *fill*: Flash=%d B RAM=%d B; unlisted output-section gap=%d B"
        % (
            totals["explicit_fill_flash"],
            totals["explicit_fill_ram"],
            totals["unlisted_gap"],
        )
    )

    symbols = analysis["linker_symbols"]
    if "_ebss" in symbols and "_estack" in symbols:
        gap = symbols["_estack"] - symbols["_ebss"]
        print(
            "_ebss=0x%08x _estack=0x%08x address gap=%d B"
            % (symbols["_ebss"], symbols["_estack"], gap)
        )

    group_map = {
        "object": ("objects", "Object/archive member ranking"),
        "archive": ("archives", "Archive ranking"),
        "section": ("input_sections", "Input section ranking"),
        "symbol": ("symbols", "Symbol/input-section ranking"),
    }
    key, title = group_map[group]
    print_table(title, analysis[key], top, "flash")
    print("\nOutput sections")
    print("%-18s %-10s %12s %12s %12s" % ("section", "kind", "size B", "Flash B", "RAM B"))
    print("-" * 70)
    for output in analysis["outputs"]:
        if output["size"] == 0:
            continue
        print(
            "%-18s %-10s %12d %12d %12d"
            % (output["name"], output["kind"], output["size"], output["flash"], output["ram"])
        )
    for warning in analysis["warnings"]:
        print("WARNING: %s" % warning, file=sys.stderr)


def print_diff(base, other, top):
    print("Flash/RAM delta: %s -> %s" % (base["map"], other["map"]))
    print(
        "total Flash: %d -> %d (%+d B)"
        % (
            base["totals"]["flash"],
            other["totals"]["flash"],
            other["totals"]["flash"] - base["totals"]["flash"],
        )
    )
    print(
        "total RAM:   %d -> %d (%+d B)"
        % (
            base["totals"]["ram"],
            other["totals"]["ram"],
            other["totals"]["ram"] - base["totals"]["ram"],
        )
    )
    names = set(base["objects"]) | set(other["objects"])
    rows = []
    for name in names:
        old = base["objects"].get(name, new_bucket())
        new = other["objects"].get(name, new_bucket())
        df = new["flash"] - old["flash"]
        dr = new["ram"] - old["ram"]
        if df or dr:
            rows.append((name, old["flash"], new["flash"], df, old["ram"], new["ram"], dr))
    rows.sort(key=lambda row: abs(row[3]) + abs(row[6]), reverse=True)
    print(
        "\n%-34s %18s %18s" % ("object", "Flash old/new/delta", "RAM old/new/delta")
    )
    print("-" * 80)
    for name, oldf, newf, df, oldr, newr, dr in rows[:top]:
        display = name if len(name) <= 34 else name[:31] + "..."
        print(
            "%-34s %6d %6d %+6d %6d %6d %+6d"
            % (display, oldf, newf, df, oldr, newr, dr)
        )


def self_test():
    fixture = """Memory Configuration

Name             Origin             Length             Attributes
FLASH            0x00000000         0x00010000         xr
RAM              0x20000000         0x00004000         xrw

Linker script and memory map

.text           0x00000000       0x10
 .text.a        0x00000000        0x4 a.o
                0x00000000                func_a
 *fill*         0x00000004        0x4
 .text.b
                0x00000008        0x8 libx.a(b.o)

.data           0x20000000        0x8 load address 0x00000010
 .data.a        0x20000000        0x4 a.o
 .data.b        0x20000004        0x4 libx.a(b.o)

.bss            0x20000008        0x4
 .bss.a         0x20000008        0x4 a.o
OUTPUT(firmware.elf elf32-littlearm)
"""
    path = os.path.join("/tmp", "fwp01-map-selftest.map")
    with open(path, "w", encoding="utf-8") as handle:
        handle.write(fixture)
    result = parse_map(path)
    assert result["objects"]["a.o"] == {"flash": 8, "ram": 8}
    assert result["objects"]["libx.a(b.o)"] == {"flash": 12, "ram": 4}
    assert result["totals"]["flash"] == 24
    assert result["totals"]["ram"] == 12
    assert result["symbols"]["a.o :: func_a"]["flash"] == 4
    os.remove(path)
    print("self-test: PASS (two-line input sections, archive member, .data LMA/VMA, .bss)")


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("map", nargs="?", help="GNU ld .map file")
    parser.add_argument("--group", choices=("object", "archive", "section", "symbol"), default="object")
    parser.add_argument("--top", type=int, default=10)
    parser.add_argument("--size-file", help="optional arm-none-eabi-size output for cross-check")
    parser.add_argument("--json-out", help="write structured analysis to this JSON file")
    parser.add_argument("--diff", metavar="OTHER_MAP", help="compare this map with another map by object")
    parser.add_argument("--selftest", action="store_true", help="run parser unit fixture")
    args = parser.parse_args()

    if args.selftest:
        self_test()
        if not args.map:
            return 0
    if not args.map:
        parser.error("map path is required unless --selftest is used alone")

    analysis = parse_map(args.map)
    if args.size_file:
        size_info = parse_size_file(args.size_file)
        check_size_cross_reference(analysis, size_info)
        print(
            "size cross-check: PASS (text+data=%d, data+bss=%d)"
            % (size_info["text"] + size_info["data"], size_info["data"] + size_info["bss"])
        )

    if args.json_out:
        with open(args.json_out, "w", encoding="utf-8") as handle:
            json.dump(analysis, handle, ensure_ascii=False, indent=2, sort_keys=True)
            handle.write("\n")

    if args.diff:
        other = parse_map(args.diff)
        print_diff(analysis, other, args.top)
    else:
        print_analysis(analysis, args.group, args.top)
    return 0


if __name__ == "__main__":
    sys.exit(main())
