#!/usr/bin/env python3
"""List the physical headers of a GNU ar archive without extracting members."""

import argparse
import struct
from pathlib import Path

HEADER_SIZE = 60
HEADER = struct.Struct("16s12s6s6s8s10s2s")


def decode_text(raw):
    return raw.decode("ascii", errors="replace").strip()


def main():
    parser = argparse.ArgumentParser(
        description="Decode GNU ar member headers; this is not an ELF parser."
    )
    parser.add_argument("archive", type=Path)
    args = parser.parse_args()

    data = args.archive.read_bytes()
    if data.startswith(b"!<arch>\n"):
        thin = False
    elif data.startswith(b"!<thin>\n"):
        thin = True
    else:
        raise SystemExit("not an ar archive (expected !<arch> or !<thin>)")

    print(f"archive={args.archive}")
    print(f"magic={'!<thin>' if thin else '!<arch>'}")
    print(f"file_size={len(data)} thin={str(thin).lower()}")
    print("idx header_off name_field size_field mode stored_bytes resolved_name")

    offset = 8
    index = 0
    long_names = b""
    pending = []

    while offset < len(data):
        header_off = offset
        if offset + HEADER_SIZE > len(data):
            print(f"TRAILING bytes at {offset}: {len(data) - offset}")
            break
        fields = HEADER.unpack_from(data, offset)
        if fields[-1] != b"`\n":
            print(f"INVALID header terminator at {header_off}: {fields[-1]!r}")
            break

        raw_name = decode_text(fields[0])
        size_text = decode_text(fields[5])
        try:
            size = int(size_text, 10)
        except ValueError:
            print(f"INVALID size at {header_off}: {size_text!r}")
            break
        mode = decode_text(fields[4])
        data_off = offset + HEADER_SIZE
        special = raw_name in ("/", "//", "/SYM64/")
        stored = size if not thin or special else 0

        resolved = raw_name
        if raw_name not in ("/", "//", "/SYM64/") and resolved.endswith("/"):
            resolved = resolved[:-1]
        if raw_name == "//":
            long_names = data[data_off:data_off + size]
        elif raw_name.startswith("/") and raw_name[1:].isdigit():
            name_offset = int(raw_name[1:], 10)
            end = long_names.find(b"/\n", name_offset)
            if end < 0:
                end = long_names.find(b"\n", name_offset)
            if end >= 0:
                resolved = long_names[name_offset:end].decode(
                    "utf-8", errors="replace"
                )

        pending.append(
            (index, header_off, raw_name, size_text, mode, stored, resolved)
        )
        index += 1
        offset = data_off + stored
        if not thin and size % 2:
            offset += 1

    for row in pending:
        print(
            "{idx} {header_off} {name_field} {size_field} {mode} "
            "{stored_bytes} {resolved_name}".format(
                idx=row[0], header_off=row[1], name_field=row[2],
                size_field=row[3], mode=row[4], stored_bytes=row[5],
                resolved_name=row[6],
            )
        )

    if offset != len(data):
        print(f"STOP offset={offset} file_size={len(data)}")


if __name__ == "__main__":
    main()
