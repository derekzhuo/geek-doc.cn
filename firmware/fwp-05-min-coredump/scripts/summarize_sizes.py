#!/usr/bin/env python3
"""Summarize measured dump sizes from parser JSON reports."""

import argparse
import json
from pathlib import Path


def main():
    parser = argparse.ArgumentParser()
    parser.add_argument("reports", nargs="+", type=Path)
    args = parser.parse_args()

    print("VARIANT TOTAL_B FIXED_B STACK_B RAM_B TRAILER_B HEX_PAYLOAD_CHARS")
    for path in sorted(args.reports):
        report = json.loads(path.read_text())
        fields = report["fields"]
        stack_len = fields["stack_len"]
        ram_len = fields["ram_len"]
        fixed = 128
        total = report["size"]
        variant = path.stem.removeprefix("parse-")
        print(
            f"{variant} {total} {fixed} {stack_len} {ram_len} 8 {total * 2}"
        )


if __name__ == "__main__":
    raise SystemExit(main())
