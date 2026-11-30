#!/usr/bin/env python3
"""Inspect Yosys JSON output without translating its attributes into hardware claims."""

import json
import pathlib
import sys


def inspect(path: pathlib.Path, expect_init: str | None, label: str) -> int:
    if not path.is_file() or path.stat().st_size == 0:
        print(f"JSON_CHECK_FAIL label={label} reason=missing_or_empty")
        return 1
    data = json.loads(path.read_text(encoding="utf-8"))
    modules = data.get("modules", {})
    if len(modules) != 1:
        print(f"JSON_CHECK_FAIL label={label} reason=module_count={len(modules)}")
        return 1
    module = next(iter(modules.values()))
    q = module.get("netnames", {}).get("q")
    if q is None:
        print(f"JSON_CHECK_FAIL label={label} reason=q_net_missing")
        return 1
    actual = q.get("attributes", {}).get("init")
    if actual != expect_init:
        print(f"JSON_CHECK_FAIL label={label} got={actual!r} expected={expect_init!r}")
        return 1
    print(f"JSON_CHECK_OK label={label} q_init={actual!r}")
    return 0


if __name__ == "__main__":
    if len(sys.argv) != 4:
        raise SystemExit("usage: check_netlist.py JSON EXPECTED_INIT_OR_NONE LABEL")
    expected = None if sys.argv[2] == "NONE" else sys.argv[2]
    raise SystemExit(inspect(pathlib.Path(sys.argv[1]), expected, sys.argv[3]))
