#!/usr/bin/env python3
"""Regression tests for note boundary checks; standard library only."""

import struct

from note_walk import ElfFile


def parse(blob):
    elf = object.__new__(ElfFile)
    elf.data = blob
    elf.path = "<synthetic-note>"
    return list(elf.notes(0, len(blob)))


def header(namesz, descsz, note_type=0x4242):
    return struct.pack("<III", namesz, descsz, note_type)


def expect_truncated(label, blob):
    try:
        parse(blob)
    except ValueError as exc:
        if "truncated note" not in str(exc):
            raise AssertionError(f"{label}: unexpected error: {exc}") from exc
    else:
        raise AssertionError(f"{label}: truncated note was accepted")
    print(f"ok - {label} rejected")


def main():
    # 12-byte header + 10-byte name padded to 12 + 3-byte desc padded to 4.
    owner = b"LONGOWNER\0"
    assert len(owner) == 10
    desc = b"xyz"
    long_owner = (
        header(len(owner), len(desc))
        + owner
        + b"\0\0"
        + desc
        + b"\0"
    )
    assert len(long_owner) == 28
    notes = parse(long_owner)
    assert len(notes) == 1
    assert notes[0]["name"] == owner
    assert notes[0]["desc"] == desc
    assert notes[0]["next"] == 28
    print("ok - legal namesz=10, descsz=3 note with total size 28 accepted")

    empty_desc = header(4, 0, 3) + b"GNU\0"
    notes = parse(empty_desc)
    assert len(notes) == 1
    assert notes[0]["desc"] == b""
    assert notes[0]["next"] == 16
    print("ok - descsz=0 note accepted")

    expect_truncated("truncated header", b"\0" * 11)

    truncated_name = header(10, 3) + b"short"
    expect_truncated("truncated name", truncated_name)

    truncated_desc = header(4, 4) + b"GNU\0" + b"ab"
    expect_truncated("truncated descriptor", truncated_desc)


if __name__ == "__main__":
    main()
