#!/usr/bin/env python3
"""Validate and decode FWP5 minimal firmware coredumps."""

import argparse
import json
import re
import struct
import subprocess
import sys
import zlib
from pathlib import Path

MAGIC = b"FWP5"
END_MAGIC = b"END5"
VERSION = 1
HEADER_LEN = 64
REGS_OFFSET = 64
REGS_LEN = 64
DATA_OFFSET = 128
TRAILER_LEN = 8
MIN_LEN = DATA_OFFSET + TRAILER_LEN

U32_FIELDS = {
    "total_len": 8,
    "flags": 12,
    "event_id": 16,
    "exc_return": 20,
    "frame_ptr": 24,
    "stack_start": 28,
    "stack_len": 32,
    "ram_addr": 36,
    "ram_len": 40,
    "ram_crc32": 44,
    "image_id": 48,
    "stack_bottom": 56,
    "stack_top": 60,
}

REG_NAMES = [
    "r0", "r1", "r2", "r3", "r12", "sp", "lr", "pc",
    "xpsr", "msp", "psp", "cfsr", "hfsr", "mmfar", "bfar", "shcsr",
]


class DumpError(Exception):
    def __init__(self, reason, detail=""):
        super().__init__(reason)
        self.reason = reason
        self.detail = detail


def u16(data, offset):
    return struct.unpack_from("<H", data, offset)[0]


def u32(data, offset):
    return struct.unpack_from("<I", data, offset)[0]


def crc32_ieee(data):
    return zlib.crc32(data) & 0xFFFFFFFF


def extract_dump(log_text, index=0):
    matches = re.findall(r"FWP5_DUMP\s+([0-9A-Fa-f]+)", log_text)
    if not matches:
        raise DumpError("NO_DUMP", "log has no FWP5_DUMP hex line")
    if index >= len(matches):
        raise DumpError("DUMP_INDEX_OUT_OF_RANGE", f"index={index} count={len(matches)}")
    try:
        return bytes.fromhex(matches[index])
    except ValueError as exc:
        raise DumpError("BAD_HEX", str(exc)) from exc


def parse_dump(data, verify_frame=True):
    if len(data) < HEADER_LEN:
        raise DumpError("TRUNCATED_HEADER", f"actual={len(data)} minimum={HEADER_LEN}")
    if data[:4] != MAGIC:
        raise DumpError("BAD_MAGIC", f"expected={MAGIC!r} actual={data[:4]!r}")

    declared_total = u32(data, 8)
    if len(data) < declared_total:
        raise DumpError("TRUNCATED", f"declared={declared_total} actual={len(data)}")
    if len(data) != declared_total:
        raise DumpError("LENGTH_MISMATCH", f"declared={declared_total} actual={len(data)}")
    if declared_total < MIN_LEN:
        raise DumpError("BAD_LAYOUT", f"total_len={declared_total} minimum={MIN_LEN}")

    if u16(data, 4) != VERSION:
        raise DumpError("UNSUPPORTED_VERSION", f"version={u16(data, 4)}")
    if u16(data, 6) != HEADER_LEN:
        raise DumpError("BAD_HEADER_LEN", f"header_len={u16(data, 6)}")
    if u16(data, 52) != REGS_OFFSET or u16(data, 54) != REGS_LEN:
        raise DumpError("BAD_REGS_LAYOUT", "expected offset=64 length=64")

    fields = {name: u32(data, offset) for name, offset in U32_FIELDS.items()}
    stack_len = fields["stack_len"]
    ram_len = fields["ram_len"]
    expected_total = DATA_OFFSET + stack_len + ram_len + TRAILER_LEN
    if declared_total != expected_total:
        raise DumpError(
            "BAD_LAYOUT",
            f"total_len={declared_total} expected={expected_total} stack={stack_len} ram={ram_len}",
        )

    if fields["flags"] & 0x01:
        if stack_len == 0:
            raise DumpError("BAD_LAYOUT", "stack valid but stack_len=0")
        if not (fields["stack_bottom"] <= fields["frame_ptr"] < fields["stack_top"]):
            raise DumpError("STACK_PTR_OUT_OF_RANGE")
        if fields["stack_start"] != fields["frame_ptr"]:
            raise DumpError("BAD_STACK_START")
        if fields["stack_start"] + stack_len > fields["stack_top"]:
            raise DumpError("STACK_RANGE_OUT_OF_BOUNDS")
    elif stack_len:
        raise DumpError("BAD_LAYOUT", "stack invalid but stack_len nonzero")

    if fields["flags"] & 0x02:
        if ram_len == 0:
            raise DumpError("BAD_LAYOUT", "ram valid but ram_len=0")
    elif ram_len:
        raise DumpError("BAD_LAYOUT", "ram invalid but ram_len nonzero")

    crc_offset = DATA_OFFSET + stack_len + ram_len
    stored_crc = u32(data, crc_offset)
    calculated_crc = crc32_ieee(data[:crc_offset])
    if stored_crc != calculated_crc:
        raise DumpError(
            "CRC_MISMATCH",
            f"stored=0x{stored_crc:08X} calculated=0x{calculated_crc:08X}",
        )
    if data[crc_offset + 4:crc_offset + 8] != END_MAGIC:
        raise DumpError("BAD_END_MAGIC", f"actual={data[crc_offset + 4:crc_offset + 8]!r}")

    ram_offset = DATA_OFFSET + stack_len
    ram_bytes = data[ram_offset:ram_offset + ram_len]
    if ram_len:
        actual_ram_crc = crc32_ieee(ram_bytes)
        if actual_ram_crc != fields["ram_crc32"]:
            raise DumpError(
                "RAM_CRC_MISMATCH",
                f"stored=0x{fields['ram_crc32']:08X} calculated=0x{actual_ram_crc:08X}",
            )

    regs = {
        name: u32(data, REGS_OFFSET + index * 4)
        for index, name in enumerate(REG_NAMES)
    }

    frame_status = "not_captured"
    if verify_frame and stack_len >= 32 and fields["stack_start"] == fields["frame_ptr"]:
        frame_words = struct.unpack_from("<8I", data, DATA_OFFSET)
        expected = [
            regs["r0"], regs["r1"], regs["r2"], regs["r3"],
            regs["r12"], regs["lr"], regs["pc"], regs["xpsr"],
        ]
        if list(frame_words) != expected:
            raise DumpError(
                "FRAME_MISMATCH",
                f"stack={[f'0x{x:08X}' for x in frame_words]} regs={[f'0x{x:08X}' for x in expected]}",
            )
        frame_status = "ok"

    return {
        "fields": fields,
        "regs": regs,
        "stack": data[DATA_OFFSET:DATA_OFFSET + stack_len],
        "ram": ram_bytes,
        "crc_offset": crc_offset,
        "stored_crc": stored_crc,
        "calculated_crc": calculated_crc,
        "frame_status": frame_status,
    }


def symbolize(elf, addresses, addr2line):
    if not addresses:
        return []
    cmd = [addr2line, "-f", "-C", "-s", "-e", str(elf)]
    cmd.extend(f"0x{address:X}" for address in addresses)
    proc = subprocess.run(cmd, text=True, capture_output=True, check=False)
    if proc.returncode != 0:
        raise DumpError("ADDR2LINE_FAILED", proc.stderr.strip())
    lines = proc.stdout.splitlines()
    if len(lines) != len(addresses) * 2:
        raise DumpError("ADDR2LINE_OUTPUT", f"lines={len(lines)} expected={len(addresses) * 2}")

    result = []
    for index, address in enumerate(addresses):
        function = lines[index * 2].strip()
        location = lines[index * 2 + 1].strip()
        result.append({
            "query": address,
            "function": function,
            "location": location,
            "mapped": not (function in {"??", "?? ()"} and location.startswith("??")),
        })
    return result


def format_hex(value):
    return f"0x{value:08X}"


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    source = parser.add_mutually_exclusive_group(required=True)
    source.add_argument("--log", type=Path, help="QEMU log containing FWP5_DUMP")
    source.add_argument("--file", type=Path, help="binary dump file")
    parser.add_argument("--index", type=int, default=0, help="dump index within log")
    parser.add_argument("--elf", type=Path)
    parser.add_argument("--addr2line", default="arm-none-eabi-addr2line")
    parser.add_argument("--out", type=Path, help="write extracted binary dump")
    parser.add_argument("--json", dest="json_out", type=Path)
    parser.add_argument("--no-stack-scan", action="store_true")
    args = parser.parse_args()

    try:
        if args.log:
            dump_bytes = extract_dump(args.log.read_text(errors="replace"), args.index)
        else:
            dump_bytes = args.file.read_bytes()

        parsed = parse_dump(dump_bytes)
        fields = parsed["fields"]
        regs = parsed["regs"]

        if args.out:
            args.out.parent.mkdir(parents=True, exist_ok=True)
            args.out.write_bytes(dump_bytes)

        symbols = {}
        stack_symbols = []
        if args.elf:
            lr_query = regs["lr"] & ~1
            addresses = [regs["pc"], lr_query]
            pc_info, lr_info = symbolize(args.elf, addresses, args.addr2line)
            symbols = {"pc": pc_info, "lr": lr_info, "lr_query": lr_query}

            if not args.no_stack_scan and len(parsed["stack"]) >= 4:
                candidates = []
                seen = set()
                for offset in range(0, len(parsed["stack"]) - 3, 4):
                    value = struct.unpack_from("<I", parsed["stack"], offset)[0]
                    query = value & ~1
                    if (value & 1) and query not in seen:
                        seen.add(query)
                        candidates.append((offset, value, query))
                infos = symbolize(args.elf, [item[2] for item in candidates], args.addr2line)
                for (offset, value, _), info in zip(candidates, infos):
                    if info["mapped"]:
                        stack_symbols.append({
                            "offset": offset,
                            "value": value,
                            **info,
                        })

        report = {
            "result": "ACCEPTED",
            "size": len(dump_bytes),
            "version": VERSION,
            "fields": fields,
            "regs": regs,
            "crc32": f"0x{parsed['calculated_crc']:08X}",
            "frame_consistency": parsed["frame_status"],
            "pc": symbols.get("pc"),
            "lr": symbols.get("lr"),
            "stack_symbols": stack_symbols,
            "elf": args.elf.name if args.elf else None,
        }
        if args.json_out:
            args.json_out.parent.mkdir(parents=True, exist_ok=True)
            args.json_out.write_text(json.dumps(report, ensure_ascii=False, indent=2) + "\n")

        print("PARSE_RESULT=ACCEPTED")
        print(f"DUMP_SIZE={len(dump_bytes)}")
        print(f"FORMAT_VERSION={u16(dump_bytes, 4)}")
        print(f"EVENT_ID={fields['event_id']}")
        print(f"EXC_RETURN={format_hex(fields['exc_return'])}")
        print(f"FRAME_PTR={format_hex(fields['frame_ptr'])}")
        print(f"STACK_RANGE={format_hex(fields['stack_start'])}..{format_hex(fields['stack_start'] + fields['stack_len'])} LEN={fields['stack_len']}")
        print(f"RAM_RANGE={format_hex(fields['ram_addr'])}..{format_hex(fields['ram_addr'] + fields['ram_len'])} LEN={fields['ram_len']}")
        print(f"RAM_CRC32={format_hex(fields['ram_crc32'])}")
        print(f"WHOLE_CRC32={format_hex(parsed['calculated_crc'])} CRC_OFFSET={parsed['crc_offset']}")
        for name in REG_NAMES:
            print(f"REG_{name.upper()}={format_hex(regs[name])}")
        print(f"FRAME_CONSISTENCY={parsed['frame_status']}")

        if symbols:
            pc = symbols["pc"]
            lr = symbols["lr"]
            print(f"PC_SYMBOL=0x{regs['pc']:X} {pc['function']} {pc['location']}")
            print(f"LR_SYMBOL=0x{regs['lr']:X} QUERY=0x{symbols['lr_query']:X} {lr['function']} {lr['location']}")
            for item in stack_symbols:
                print(
                    f"STACK_CODE offset=0x{item['offset']:03X} value=0x{item['value']:08X} "
                    f"{item['function']} {item['location']}"
                )
        return 0

    except DumpError as exc:
        detail = f" DETAIL={exc.detail}" if exc.detail else ""
        print(f"PARSE_RESULT=REJECTED REASON={exc.reason}{detail}", file=sys.stderr)
        return 1
    except OSError as exc:
        print(f"PARSE_RESULT=REJECTED REASON=IO_ERROR DETAIL={exc.strerror}", file=sys.stderr)
        return 1


if __name__ == "__main__":
    raise SystemExit(main())
