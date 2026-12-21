#!/usr/bin/env python3
"""Check PTE relationships and the complete 75-item usertests inventory."""

import argparse
import json
import re
from pathlib import Path

ANSI_ESCAPE = re.compile(r"\x1b\[[0-?]*[ -/]*[@-~]")
ENTER = re.compile(
    r"XO012 ENTER phase=(exec|run) n=(\d+) pid=(\d+) name=(\S+) "
    r"va=([0-9a-f]+) alloc=(\d+) root=(?:0x)?([0-9a-f]+) ra=([0-9a-f]+)"
)
LEVEL = re.compile(
    r"XO012 L([012]) va=([0-9a-f]+) idx=(\d+) tbl=(?:0x)?([0-9a-f]+) "
    r"pte@(?:0x)?([0-9a-f]+)"
)
LEVEL_VALUE = re.compile(
    r"XO012 L([12]) val=([0-9a-f]+) (HIT|ALLOC)(?: child=([0-9a-f]+))?"
)
LEAF_VALUE = re.compile(
    r"XO012 L0 val=([0-9a-f]+) leaf_pa=([0-9a-f]+) V=(\d) U=(\d) W=(\d)"
)
MAP = re.compile(
    r"XO012 MAP va=0 pte@(?:0x)?([0-9a-f]+) val=([0-9a-f]+) "
    r"leaf_pa=([0-9a-f]+) perm=([0-9a-f]+)"
)


def clean_log(path):
    text = path.read_text(encoding="utf-8", errors="replace")
    text = ANSI_ESCAPE.sub("", text).replace("\r\n", "\n").replace("\r", "\n")
    return text


def px(level, va):
    return (va >> (12 + 9 * level)) & 0x1FF


def pte_pa(value):
    return (value >> 10) << 12


def parse_walk(text):
    records = []
    current = None
    map_event = None

    for line in text.splitlines():
        match = ENTER.search(line)
        if match:
            current = {
                "phase": match.group(1),
                "n": int(match.group(2)),
                "pid": int(match.group(3)),
                "name": match.group(4),
                "va": int(match.group(5), 16),
                "alloc": int(match.group(6)),
                "root": int(match.group(7), 16),
                "ra": match.group(8),
                "levels": {},
                "leaf": None,
            }
            records.append(current)
            continue

        match = LEVEL.search(line)
        if match and current is not None:
            level = int(match.group(1))
            current["levels"][level] = {
                "va": int(match.group(2), 16),
                "idx": int(match.group(3)),
                "tbl": int(match.group(4), 16),
                "pte_addr": int(match.group(5), 16),
            }
            continue

        match = LEVEL_VALUE.search(line)
        if match and current is not None:
            level = int(match.group(1))
            entry = current["levels"][level]
            entry["value"] = int(match.group(2), 16)
            entry["action"] = match.group(3)
            entry["child"] = int(match.group(4), 16)
            continue

        match = LEAF_VALUE.search(line)
        if match and current is not None:
            current["leaf"] = {
                "value": int(match.group(1), 16),
                "pa": int(match.group(2), 16),
                "V": int(match.group(3)),
                "U": int(match.group(4)),
                "W": int(match.group(5)),
            }
            continue

        match = MAP.search(line)
        if match:
            map_event = {
                "pte_addr": int(match.group(1), 16),
                "value": int(match.group(2), 16),
                "pa": int(match.group(3), 16),
                "perm": int(match.group(4), 16),
            }

    return records, map_event


def verify_trace(results, errors):
    path = results / "trace.log"
    if not path.is_file():
        return None
    text = clean_log(path)
    records, map_event = parse_walk(text)
    by_key = {(r["phase"], r["n"]): r for r in records}

    if len(records) != 6:
        errors.append(f"expected 6 selected walk records, found {len(records)}")
    expected = {
        ("exec", 1): (0x3FFFFFF000, 1),
        ("exec", 2): (0x3FFFFFE000, 1),
        ("exec", 3): (0, 1),
        ("exec", 4): (0, 0),
        ("run", 1): (0, 0),
        ("run", 2): (0x3000, 0),
    }
    for key, (va, alloc) in expected.items():
        record = by_key.get(key)
        if record is None:
            errors.append(f"missing walk {key}")
            continue
        if record["va"] != va or record["alloc"] != alloc:
            errors.append(f"walk {key} has unexpected va/alloc")
        if record["pid"] != 3:
            errors.append(f"walk {key} did not run for pid 3")

    for record in records:
        va = record["va"]
        levels = record["levels"]
        if set(levels) != {0, 1, 2} or record["leaf"] is None:
            errors.append(f"incomplete level log for {record['phase']} {record['n']}")
            continue
        root = record["root"]
        if levels[2]["tbl"] != root:
            errors.append(f"root mismatch for {record['phase']} {record['n']}")
        for level in (2, 1, 0):
            entry = levels[level]
            if entry["idx"] != px(level, va):
                errors.append(f"index mismatch at L{level} for {va:#x}")
            if entry["pte_addr"] != entry["tbl"] + entry["idx"] * 8:
                errors.append(f"PTE address mismatch at L{level} for {va:#x}")
        for level in (2, 1):
            entry = levels[level]
            if "value" not in entry or "child" not in entry:
                errors.append(f"missing L{level} value for {record['phase']} {record['n']}")
                continue
            if not (entry["value"] & 1):
                errors.append(f"valid-looking action with PTE_V=0 at L{level}")
            if pte_pa(entry["value"]) != entry["child"]:
                errors.append(f"child PA mismatch at L{level} for {va:#x}")
            if levels[level - 1]["tbl"] != entry["child"]:
                errors.append(f"child table mismatch at L{level} for {va:#x}")
        if record["leaf"]["pa"] != pte_pa(record["leaf"]["value"]):
            errors.append(f"leaf PA mismatch for {va:#x}")

    exec3 = by_key.get(("exec", 3))
    exec4 = by_key.get(("exec", 4))
    run1 = by_key.get(("run", 1))
    run2 = by_key.get(("run", 2))
    if exec3:
        if exec3["levels"][2]["action"] != "ALLOC":
            errors.append("exec n3 L2 was not ALLOC")
        if exec3["levels"][1]["action"] != "ALLOC":
            errors.append("exec n3 L1 was not ALLOC")
        if exec3["leaf"]["value"] != 0:
            errors.append("exec n3 leaf was not zero when walk returned")
    if map_event is None:
        errors.append("missing mappages MAP event")
    elif exec3 and map_event["pte_addr"] != exec3["levels"][0]["pte_addr"]:
        errors.append("MAP pte differs from exec n3 L0 pte")
    elif map_event and not (map_event["value"] & 1):
        errors.append("MAP value has PTE_V=0")
    if exec4 and map_event:
        if exec4["leaf"]["value"] != map_event["value"]:
            errors.append("walkaddr leaf differs from MAP value")
        if (exec4["leaf"]["V"], exec4["leaf"]["U"], exec4["leaf"]["W"]) != (1, 1, 0):
            errors.append("unexpected exec n3 leaf flags")
    if run1 and exec4:
        if run1["leaf"]["pa"] != exec4["leaf"]["pa"]:
            errors.append("ls VA 0 does not point at the same physical page")
    if run2 and run2["levels"][0]["idx"] != 3:
        errors.append("ls VA 0x3000 did not select L0 index 3")

    return {
        "walk_records": len(records),
        "root": f"{exec3['root']:#x}" if exec3 else None,
        "exec_va0": exec3,
        "map_va0": map_event,
        "walkaddr_va0": exec4,
        "ls_va0": run1,
        "ls_va3000": run2,
    }


def verify_regression(results, errors):
    log_path = results / "usertests-cpus1.log"
    json_path = results / "usertests-cpus1.json"
    inventory_path = results / "test-inventory.txt"
    if not log_path.is_file() or not json_path.is_file():
        return None

    metadata = json.loads(json_path.read_text(encoding="utf-8"))
    inventory = []
    if inventory_path.is_file():
        for line in inventory_path.read_text(encoding="utf-8").splitlines():
            if ":" in line:
                inventory.append(line.split(":", 1)[1])
    else:
        errors.append("missing test-inventory.txt")

    order = metadata.get("test_order", [])
    outcomes = metadata.get("outcomes", {})
    if metadata.get("status") != "passed":
        errors.append(f"regression status is {metadata.get('status')}")
    if "ALL TESTS PASSED" not in clean_log(log_path):
        errors.append("regression log lacks ALL TESTS PASSED")
    if inventory and order != inventory:
        missing = sorted(set(inventory) - set(order))
        extra = sorted(set(order) - set(inventory))
        errors.append(
            f"test order/inventory mismatch: {len(order)} started, "
            f"{len(inventory)} expected, missing={missing}, extra={extra}"
        )
    if metadata.get("tests_ok") != len(inventory) or len(inventory) != 75:
        errors.append(
            f"expected 75 OK tests, got {metadata.get('tests_ok')} OK "
            f"and {len(inventory)} inventory entries"
        )
    if metadata.get("tests_failed") != 0 or metadata.get("tests_unfinished") != 0:
        errors.append("regression contains failed or unfinished tests")
    timing = metadata.get("timing") or {}
    if timing.get("qemu_rc") != 0:
        errors.append(f"QEMU rc is {timing.get('qemu_rc')}")

    return {
        "status": metadata.get("status"),
        "inventory": len(inventory),
        "started": len(order),
        "ok": metadata.get("tests_ok"),
        "failed": metadata.get("tests_failed"),
        "unfinished": metadata.get("tests_unfinished"),
        "test_phase_seconds": metadata.get("command_phase_seconds"),
        "qemu_wall_ms": timing.get("qemu_wall_ms"),
        "qemu_rc": timing.get("qemu_rc"),
    }


def main():
    parser = argparse.ArgumentParser()
    parser.add_argument("--results", default="results")
    args = parser.parse_args()
    results = Path(args.results)
    errors = []
    trace = verify_trace(results, errors)
    regression = verify_regression(results, errors)

    summary = {"trace": trace, "regression": regression, "errors": errors}
    (results / "summary.json").write_text(
        json.dumps(summary, ensure_ascii=False, indent=2) + "\n", encoding="utf-8"
    )

    lines = ["# walk 实验结果", ""]
    if trace is not None:
        lines.append(f"- 选定的 walk 记录：{trace['walk_records']} 条")
        lines.append("- va=0：exec 新页表的 L2/L1 均触发分配，walk 返回时 L0 仍为 0。")
        lines.append("- mappages 写入叶子后，walkaddr 以 alloc=0 再次查询并看到有效叶子。")
    if regression is not None:
        lines.append(
            f"- 恢复未插桩源码后：{regression['ok']}/{regression['inventory']} 项 OK，"
            f"failed={regression['failed']}，unfinished={regression['unfinished']}。"
        )
        lines.append(f"- 测试阶段：{regression['test_phase_seconds']} 秒（主机串口观测口径）。")
    if errors:
        lines.extend(["", "## 校验失败", ""])
        lines.extend(f"- {error}" for error in errors)
    else:
        lines.extend(["", "所有自动一致性检查通过。"])
    (results / "summary.md").write_text("\n".join(lines) + "\n", encoding="utf-8")

    if errors:
        for error in errors:
            print(f"XO012_VERIFY_FAIL {error}")
        return 1
    print(
        "XO012_VERIFY_OK "
        f"trace={'yes' if trace else 'no'} "
        f"regression={regression['status'] if regression else 'not_run'}"
    )
    return 0


if __name__ == "__main__":
    raise SystemExit(main())
