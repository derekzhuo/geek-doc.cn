#!/usr/bin/env python3
"""Recompute the xv6 kernel ELF section layout from kernel/kernel.ld and compare with real toolchain output."""

import argparse
import json
import re
from pathlib import Path

EXPECTED_COMMIT = "fa2ddcb7ca87a77af579380a6eafd5aff163b44f"
EXPECTED_IMAGE = "sha256:2dd97e02e93d44e8f4e877671b38523c827bc2544dade2564ddb40561ece521c"
EXPECTED_ENTRY_SYMBOL = "_entry"
EXPECTED_SECTIONS = [".text", ".rodata", ".data", ".bss"]
TRAMPOLINE_SIZE = 0x1000
PAGE_SIZE = 0x1000


def check(cond, message, errors):
    if not cond:
        errors.append(message)
    return bool(cond)


def align_up(value, alignment):
    return (value + alignment - 1) & ~(alignment - 1)


def hexs(value):
    return f"0x{value:08x}"


def sections_block(text):
    start = text.find("SECTIONS")
    if start < 0:
        return ""
    brace = text.find("{", start)
    if brace < 0:
        return ""
    depth = 0
    for i in range(brace, len(text)):
        if text[i] == "{":
            depth += 1
        elif text[i] == "}":
            depth -= 1
            if depth == 0:
                return text[brace + 1:i]
    return ""


def parse_linker_script(text):
    entry_match = re.search(r"^\s*ENTRY\(\s*([A-Za-z_][A-Za-z0-9_]*)\s*\)", text, re.MULTILINE)
    base_matches = re.findall(r"^\s*\.\s*=\s*(0x[0-9a-fA-F]+)\s*;", text, re.MULTILINE)
    block = sections_block(text)
    names = re.findall(r"^\s*(\.[A-Za-z0-9_]+)\s*:\s*\{", block, re.MULTILINE)
    first_obj = re.search(r"kernel/entry\.o\(\s*([A-Za-z_][A-Za-z0-9_]*)\s*\)", block)
    return {
        "entry_symbol": entry_match.group(1) if entry_match else None,
        "base": int(base_matches[0], 16) if base_matches else None,
        "base_assignments": len(base_matches),
        "section_order": names,
        "entry_object_symbol": first_obj.group(1) if first_obj else None,
        "has_trampoline_align": bool(re.search(r"\.\s*=\s*ALIGN\(0x1000\);", block)),
        "has_trampoline_assert": bool(re.search(r"ASSERT\(\.\s*-\s*_trampoline\s*==\s*0x1000", block)),
        "provides_etext": bool(re.search(r"PROVIDE\(\s*etext\s*=\s*\.\s*\)", block)),
        "provides_end": bool(re.search(r"PROVIDE\(\s*end\s*=\s*\.\s*\)", block)),
        "has_at_override": bool(re.search(r"\bAT\s*\(", block)),
    }


SECTION_LINE = re.compile(
    r"^\s*(\d+)\s+(\S+)\s+([0-9a-f]+)\s+([0-9a-f]+)\s+([0-9a-f]+)\s+([0-9a-f]+)\s+(2\*\*\d+)\s*$"
)


def parse_objdump_sections(text):
    lines = text.splitlines()
    sections = {}
    for i, line in enumerate(lines):
        m = SECTION_LINE.match(line)
        if not m:
            continue
        flags_line = lines[i + 1].strip() if i + 1 < len(lines) else ""
        flags = ",".join(f.strip() for f in flags_line.split(",") if f.strip())
        sections[m.group(2)] = {
            "index": int(m.group(1)),
            "name": m.group(2),
            "size": int(m.group(3), 16),
            "vma": int(m.group(4), 16),
            "lma": int(m.group(5), 16),
            "file_off": int(m.group(6), 16),
            "align_pow": int(m.group(7).split("**")[1]),
            "flags": flags,
        }
    return sections


def parse_readelf_header(text):
    entry = re.search(r"^\s*Entry point address:\s+0x([0-9a-fA-F]+)\s*$", text, re.MULTILINE)
    elf_type = re.search(r"^\s*Type:\s+(\S+)", text, re.MULTILINE)
    machine = re.search(r"^\s*Machine:\s+(.+?)\s*$", text, re.MULTILINE)
    return {
        "entry": int(entry.group(1), 16) if entry else None,
        "type": elf_type.group(1) if elf_type else None,
        "machine": machine.group(1) if machine else None,
    }


def parse_readelf_load(text):
    m = re.search(
        r"LOAD\s+0x([0-9a-fA-F]+)\s+0x([0-9a-fA-F]+)\s+0x([0-9a-fA-F]+)\s+"
        r"0x([0-9a-fA-F]+)\s+0x([0-9a-fA-F]+)\s+(\S+)\s+0x([0-9a-fA-F]+)",
        text,
    )
    if not m:
        return None
    return {
        "offset": int(m.group(1), 16),
        "vaddr": int(m.group(2), 16),
        "paddr": int(m.group(3), 16),
        "filesz": int(m.group(4), 16),
        "memsz": int(m.group(5), 16),
        "flags": m.group(6),
        "align": int(m.group(7), 16),
    }


def parse_nm(text):
    symbols = {}
    for line in text.splitlines():
        m = re.match(r"^([0-9a-fA-F]+)\s+([A-Za-z])\s+(\S+)\s*$", line)
        if m:
            symbols[m.group(3)] = {"addr": int(m.group(1), 16), "type": m.group(2)}
    return symbols


def verify(results):
    errors = []
    needed = [
        "kernel.ld", "objdump-sections.txt", "readelf-header.txt",
        "nm-symbols.txt", "readelf-program-headers.txt", "environment.log",
        "source-commit.txt", "build-hashes.txt", "run1.log", "run1.json",
    ]
    for name in needed:
        check((results / name).is_file(), f"missing {name}", errors)
    if any((results / name).read_text(encoding="utf-8") == "" for name in needed if (results / name).is_file()):
        errors.append("one or more required evidence files are empty")
    if errors:
        return {}, errors

    ld = parse_linker_script((results / "kernel.ld").read_text(encoding="utf-8"))
    sections = parse_objdump_sections((results / "objdump-sections.txt").read_text(encoding="utf-8"))
    ehdr = parse_readelf_header((results / "readelf-header.txt").read_text(encoding="utf-8"))
    phdr = parse_readelf_load((results / "readelf-program-headers.txt").read_text(encoding="utf-8"))
    symbols = parse_nm((results / "nm-symbols.txt").read_text(encoding="utf-8"))
    boot_text = (results / "run1.log").read_text(encoding="utf-8")
    session = json.loads((results / "run1.json").read_text(encoding="utf-8"))

    commit = (results / "source-commit.txt").read_text(encoding="utf-8").strip()
    env_text = (results / "environment.log").read_text(encoding="utf-8")
    hashes_text = (results / "build-hashes.txt").read_text(encoding="utf-8")
    check(commit == EXPECTED_COMMIT, f"source commit {commit!r} != {EXPECTED_COMMIT}", errors)
    check(EXPECTED_IMAGE in env_text, "environment.log lacks the expected image ID", errors)
    check("kernel/kernel" in hashes_text and "fs.img" in hashes_text,
          "build-hashes.txt lacks kernel/kernel or fs.img", errors)
    check(len(re.findall(r"^[0-9a-f]{64}\s+\S+", hashes_text, re.MULTILINE)) >= 2,
          "build-hashes.txt lacks two 64-hex hashes", errors)

    # 1. Parse the linker script contract itself.
    check(ld["entry_symbol"] == EXPECTED_ENTRY_SYMBOL,
          f"ENTRY symbol {ld['entry_symbol']!r} != {EXPECTED_ENTRY_SYMBOL!r}", errors)
    check(ld["entry_object_symbol"] == EXPECTED_ENTRY_SYMBOL,
          f"kernel/entry.o input symbol {ld['entry_object_symbol']!r} != {EXPECTED_ENTRY_SYMBOL!r}", errors)
    check(ld["base"] == 0x80000000, f"kernel.ld base {ld['base']} != 0x80000000", errors)
    check(ld["base_assignments"] == 1,
          f"kernel.ld has {ld['base_assignments']} location assignments, expected 1", errors)
    check(ld["section_order"] == EXPECTED_SECTIONS,
          f"kernel.ld SECTIONS order {ld['section_order']} != {EXPECTED_SECTIONS}", errors)
    check(ld["has_trampoline_align"] and ld["has_trampoline_assert"],
          "kernel.ld trampoline ALIGN/ASSERT missing", errors)
    check(ld["provides_etext"] and ld["provides_end"],
          "kernel.ld PROVIDE(etext/end) missing", errors)
    check(not ld["has_at_override"], "kernel.ld uses AT(), VMA and LMA may diverge", errors)

    # 2. Recompute every VMA/LMA from the base and adjacent section sizes and alignments.
    layout = []
    cursor = ld["base"]
    if cursor is not None:
        for name in ld["section_order"]:
            sec = sections.get(name)
            if sec is None:
                errors.append(f"objdump -h lacks {name}")
                continue
            alignment = 1 << sec["align_pow"]
            expected_vma = align_up(cursor, alignment)
            check(sec["vma"] == expected_vma,
                  f"{name} VMA {hexs(sec['vma'])} != recomputed {hexs(expected_vma)} "
                  f"(align {alignment}, cursor {hexs(cursor)})", errors)
            check(sec["lma"] == expected_vma,
                  f"{name} LMA {hexs(sec['lma'])} != expected VMA {hexs(expected_vma)}", errors)
            check(sec["size"] > 0, f"{name} size is zero", errors)
            expected_flags = {
                ".text": {"CONTENTS", "ALLOC", "LOAD", "READONLY", "CODE"},
                ".rodata": {"CONTENTS", "ALLOC", "LOAD", "READONLY", "DATA"},
                ".data": {"CONTENTS", "ALLOC", "LOAD", "DATA"},
                ".bss": {"ALLOC"},
            }[name]
            flags = set(sec["flags"].split(","))
            if name == ".bss":
                check("LOAD" not in flags, ".bss must not be LOAD (no file contents)", errors)
            check(expected_flags.issubset(flags),
                  f"{name} flags {sorted(flags)} miss {sorted(expected_flags - flags)}", errors)
            layout.append({
                "name": name,
                "size": sec["size"],
                "size_hex": hexs(sec["size"]),
                "vma": sec["vma"],
                "vma_hex": hexs(sec["vma"]),
                "lma": sec["lma"],
                "lma_hex": hexs(sec["lma"]),
                "file_off": sec["file_off"],
                "align": alignment,
                "expected_vma": expected_vma,
                "expected_vma_hex": hexs(expected_vma),
                "flags": sec["flags"],
            })
            cursor = expected_vma + sec["size"]

    # Non-ALLOC sections (debug metadata, attributes, comments) must stay out of memory.
    for name, sec in sections.items():
        if "ALLOC" not in sec["flags"].split(","):
            check(sec["vma"] == 0 and sec["lma"] == 0,
                  f"non-ALLOC section {name} has VMA/LMA {hexs(sec['vma'])}/{hexs(sec['lma'])}", errors)

    # 3. Check linker-script symbols against the recomputed layout.
    etext = symbols.get("etext", {}).get("addr")
    end = symbols.get("end", {}).get("addr")
    trampoline = symbols.get("_trampoline", {}).get("addr")
    entry_sym = symbols.get(EXPECTED_ENTRY_SYMBOL)
    text = sections.get(".text")
    data = sections.get(".data")
    bss = sections.get(".bss")

    if text:
        check(text["size"] % PAGE_SIZE == 0,
              f".text size {hexs(text['size'])} is not page-aligned", errors)
        check(etext == text["vma"] + text["size"],
              f"etext {hexs(etext) if etext is not None else None} != .text end "
              f"{hexs(text['vma'] + text['size'])}", errors)
        check(trampoline == etext - TRAMPOLINE_SIZE,
              f"_trampoline {hexs(trampoline) if trampoline is not None else None} "
              f"!= etext - 0x1000", errors)
    if bss:
        check(end == bss["vma"] + bss["size"],
              f"end {hexs(end) if end is not None else None} != .bss end "
              f"{hexs(bss['vma'] + bss['size'])}", errors)

    # 4. ELF entry point must be the ENTRY symbol and lie at the start of .text.
    check(ehdr["type"] == "EXEC", f"ELF type {ehdr['type']!r} != EXEC", errors)
    check(ehdr["machine"] == "RISC-V", f"ELF machine {ehdr['machine']!r} != RISC-V", errors)
    check(entry_sym is not None, "nm lacks _entry symbol", errors)
    if entry_sym:
        check(entry_sym["type"] == "T", f"_entry nm type {entry_sym['type']!r} != T", errors)
    if ld["base"] is not None:
        check(ehdr["entry"] == ld["base"],
              f"readelf entry {hexs(ehdr['entry']) if ehdr['entry'] is not None else None} "
              f"!= kernel.ld base {hexs(ld['base'])}", errors)
    if entry_sym:
        check(ehdr["entry"] == entry_sym["addr"],
              f"readelf entry {hexs(ehdr['entry']) if ehdr['entry'] is not None else None} "
              f"!= nm _entry {hexs(entry_sym['addr'])}", errors)
    if text and ehdr["entry"] is not None:
        check(text["vma"] <= ehdr["entry"] < text["vma"] + text["size"],
              f"entry {hexs(ehdr['entry'])} is outside .text "
              f"[{hexs(text['vma'])}, {hexs(text['vma'] + text['size'])})", errors)
        check(ehdr["entry"] == text["vma"],
              f"entry {hexs(ehdr['entry'])} != .text VMA {hexs(text['vma'])}", errors)

    # 5. Program header must agree: one identity-mapped LOAD segment from text base to end.
    if phdr is None:
        errors.append("readelf -l lacks a LOAD segment")
    else:
        check(phdr["vaddr"] == ld["base"] and phdr["paddr"] == ld["base"],
              f"LOAD vaddr/paddr {hexs(phdr['vaddr'])}/{hexs(phdr['paddr'])} "
              f"!= kernel.ld base {hexs(ld['base'])}", errors)
        check(phdr["vaddr"] == phdr["paddr"], "LOAD segment is not identity-mapped", errors)
        if data:
            expected_filesz = data["vma"] + data["size"] - ld["base"]
            check(phdr["filesz"] == expected_filesz,
                  f"LOAD filesz {hexs(phdr['filesz'])} != .data end - base "
                  f"{hexs(expected_filesz)}", errors)
        if end is not None:
            check(phdr["memsz"] == end - ld["base"],
                  f"LOAD memsz {hexs(phdr['memsz'])} != end - base {hexs(end - ld['base'])}", errors)
        check(phdr["align"] == PAGE_SIZE, f"LOAD align {hexs(phdr['align'])} != 0x1000", errors)
        check(phdr["flags"] == "RWE", f"LOAD flags {phdr['flags']!r} != RWE", errors)

    # 6. Confirm the analyzed ELF is the one that actually boots.
    check(session.get("status") == "completed",
          f"QEMU session status {session.get('status')!r} != completed", errors)
    check(session.get("docker_exit_status") == 0,
          f"docker exit status {session.get('docker_exit_status')} != 0", errors)
    check("init: starting sh" in boot_text, "boot log lacks 'init: starting sh'", errors)
    check("$ " in boot_text and "$ ls" in boot_text, "boot log lacks shell prompt / ls", errors)
    check("xv6 kernel panic" not in boot_text, "boot log contains xv6 kernel panic", errors)
    check("unknown sys call" not in boot_text, "boot log contains unknown sys call", errors)

    parsed = {
        "linker_script": ld,
        "elf_header": {"entry": hexs(ehdr["entry"]) if ehdr["entry"] is not None else None,
                       "type": ehdr["type"], "machine": ehdr["machine"]},
        "load_segment": {k: (hexs(v) if isinstance(v, int) else v) for k, v in phdr.items()} if phdr else None,
        "symbols": {k: {"addr": hexs(v["addr"]), "type": v["type"]}
                    for k, v in symbols.items() if k in (EXPECTED_ENTRY_SYMBOL, "start", "_trampoline", "etext", "end")},
        "recomputed_layout": layout,
        "recomputed_end": hexs(cursor),
        "boot": {"status": session.get("status"), "docker_exit_status": session.get("docker_exit_status"),
                 "timing": session.get("timing")},
    }
    return parsed, errors


def main():
    ap = argparse.ArgumentParser()
    ap.add_argument("--results", default="results/local-1")
    args = ap.parse_args()
    results = Path(args.results)
    parsed, errors = verify(results)
    (results / "parsed-results.json").write_text(
        json.dumps({"source": "kernel.ld + objdump -h + readelf -h/-l + nm -n + run1.log",
                    "data": parsed}, ensure_ascii=False, indent=2) + "\n",
        encoding="utf-8",
    )
    summary = {
        "result": "PASS" if not errors else "FAIL",
        "sections_checked": len(parsed.get("recomputed_layout", [])),
        "entry_point": parsed.get("elf_header", {}).get("entry"),
        "_entry": parsed.get("symbols", {}).get("_entry", {}).get("addr"),
        "recomputed_end": parsed.get("recomputed_end"),
        "errors": errors,
    }
    (results / "verified-summary.json").write_text(
        json.dumps(summary, ensure_ascii=False, indent=2) + "\n", encoding="utf-8"
    )
    for e in errors:
        print("FAIL:", e)
    print(f"[xo007] verify {summary['result']} sections={summary['sections_checked']} "
          f"entry={summary['entry_point']} _entry={summary['_entry']} errors={len(errors)}")
    return 0 if not errors else 1


if __name__ == "__main__":
    raise SystemExit(main())
