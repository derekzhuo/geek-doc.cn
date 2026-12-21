#!/usr/bin/env python3
import gzip
import os
import sys


def newc_entry(name, mode, size, ino, data=b""):
    name_bytes = name.encode() + b"\0"
    fields = [
        ino, mode, 0, 0, 1, 0, size, 0, 0, 0, 0, len(name_bytes), 0
    ]
    header = b"070701" + b"".join(f"{value:08x}".encode() for value in fields)
    result = header + name_bytes
    result += b"\0" * ((4 - len(result) % 4) % 4)
    result += data
    result += b"\0" * ((4 - len(data) % 4) % 4)
    return result


def build(init_path, output_path):
    with open(init_path, "rb") as source:
        init_data = source.read()

    archive = b""
    ino = 1
    for directory in ("dev", "sys", "proc"):
        archive += newc_entry(directory, 0o040755, 0, ino)
        ino += 1
    archive += newc_entry("init", 0o100755, len(init_data), ino, init_data)
    archive += newc_entry("TRAILER!!!", 0, 0, ino + 1)
    archive += b"\0" * (512 - len(archive) % 512)

    with gzip.GzipFile(filename=output_path, mode="wb", mtime=0) as output:
        output.write(archive)


if __name__ == "__main__":
    if len(sys.argv) != 3:
        raise SystemExit("usage: make_initramfs.py <static-init> <output.cpio.gz>")
    build(sys.argv[1], sys.argv[2])
