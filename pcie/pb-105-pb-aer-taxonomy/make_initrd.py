#!/usr/bin/env python3
"""Append the AER collector and a late init-bottom hook to an Ubuntu initrd."""

import argparse
import os


def cpio_entry(name, data, mode, ino):
    name_b = name.encode() + b"\0"
    nlink = 2 if (mode & 0o170000) == 0o040000 else 1
    fields = [
        ino, mode, 0, 0, nlink, 0, len(data), 0, 0, 0, 0, len(name_b), 0,
    ]
    header = b"070701" + b"".join(f"{value:08x}".encode() for value in fields)
    result = header + name_b
    result += b"\0" * (-len(result) % 4)
    result += data
    result += b"\0" * (-len(data) % 4)
    return result


def main():
    parser = argparse.ArgumentParser()
    parser.add_argument("--source", required=True)
    parser.add_argument("--collector", required=True)
    parser.add_argument("--probe", required=True)
    parser.add_argument("--hook", required=True)
    parser.add_argument("--output", required=True)
    args = parser.parse_args()

    with open(args.source, "rb") as source:
        original = source.read()
    payloads = []
    for path in (args.collector, args.probe, args.hook):
        with open(path, "rb") as source:
            payloads.append(source.read())

    offset = 0
    trailer_offset = None
    while offset + 110 <= len(original):
        if original[offset:offset + 6] != b"070701":
            break
        fields = [
            int(original[offset + 6 + i * 8:offset + 14 + i * 8], 16)
            for i in range(13)
        ]
        filesize = fields[6]
        namesize = fields[11]
        name_start = offset + 110
        name = original[name_start:name_start + namesize].rstrip(b"\0")
        if name == b"TRAILER!!!":
            trailer_offset = offset
            break
        data_start = (name_start + namesize + 3) & ~3
        offset = (data_start + filesize + 3) & ~3

    if trailer_offset is None:
        raise SystemExit("TRAILER!!! not found in source initrd")

    collector, probe, hook = payloads
    archive = bytearray(original[:trailer_offset])
    archive += cpio_entry("pb105-guest-collect.sh", collector, 0o100755, 7101)
    archive += cpio_entry("pb105-aer-probe.py", probe, 0o100755, 7102)
    archive += cpio_entry("conf", b"", 0o040755, 7103)
    archive += cpio_entry("conf/param.conf", hook, 0o100644, 7104)
    archive += original[trailer_offset:]

    with open(args.output, "wb") as target:
        target.write(archive)
    os.chmod(args.output, 0o600)


if __name__ == "__main__":
    main()
