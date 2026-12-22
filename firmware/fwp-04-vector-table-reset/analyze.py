#!/usr/bin/env python3
import csv
import json
import re
import struct
from pathlib import Path

ROOT = Path(__file__).resolve().parent
RESULTS = ROOT / "results"
VARIANTS = ["correct", "bad-sp", "reset-even", "reset-wrong", "no-data", "no-bss"]


def read_symbols(variant):
    symbols = {}
    path = RESULTS / f"{variant}-symbols.txt"
    for line in path.read_text(encoding="utf-8").splitlines():
        fields = line.split()
        if len(fields) >= 3 and re.fullmatch(r"[0-9a-fA-F]+", fields[0]):
            symbols[fields[2]] = int(fields[0], 16)
    return symbols


def read_vectors(variant):
    words = []
    path = RESULTS / f"{variant}-vectors.txt"
    for line in path.read_text(encoding="utf-8").splitlines():
        fields = line.split()
        if len(fields) < 2 or not re.fullmatch(r"[0-9a-f]{4,8}", fields[0]):
            continue
        for token in fields[1:]:
            if not re.fullmatch(r"[0-9a-f]{8}", token):
                break
            words.append(struct.unpack("<I", bytes.fromhex(token))[0])
    return words


def read_kv(variant):
    values = {}
    path = RESULTS / f"{variant}-qemu.log"
    for line in path.read_text(encoding="utf-8").splitlines():
        if "=" not in line:
            continue
        key, raw = line.strip().split("=", 1)
        if re.fullmatch(r"[A-Z0-9_\[\]]+", key) and raw.startswith("0x"):
            values[key] = int(raw, 16)
    return values


def read_status(variant):
    lines = (RESULTS / f"{variant}-status.txt").read_text(encoding="utf-8").splitlines()
    status = lines[0]
    elapsed = None
    for line in lines[1:]:
        if line.startswith("elapsed_ms="):
            elapsed = int(line.split("=", 1)[1])
    return status, elapsed


def main():
    records = []
    checks = []

    def check(condition, message):
        checks.append({"ok": bool(condition), "message": message})

    for variant in VARIANTS:
        symbols = read_symbols(variant)
        vectors = read_vectors(variant)
        values = read_kv(variant)
        status, elapsed_ms = read_status(variant)
        serial_text = (RESULTS / f"{variant}-qemu.log").read_text(encoding="utf-8")
        serial_lines = sum(1 for line in serial_text.splitlines() if line.strip())

        record = {
            "variant": variant,
            "vector_sp": vectors[0] if vectors else None,
            "vector_reset": vectors[1] if len(vectors) > 1 else None,
            "reset_handler": symbols.get("Reset_Handler"),
            "default_handler": symbols.get("Default_Handler"),
            "hardfault_handler": symbols.get("HardFault_Handler"),
            "sdata": symbols.get("_sdata"),
            "edata": symbols.get("_edata"),
            "sidata": symbols.get("_sidata"),
            "sbss": symbols.get("_sbss"),
            "ebss": symbols.get("_ebss"),
            "estack": symbols.get("_estack"),
            "status": status,
            "elapsed_ms": elapsed_ms,
            "serial_nonempty_lines": serial_lines,
            "main_reached": "RUN_DONE" in serial_text,
            "hardfault_seen": "HARDFAULT" in serial_text,
            "default_seen": "DEFAULT_HANDLER" in serial_text,
            "data_bad_words": values.get("CHECK_DATA_BAD_WORDS"),
            "bss_bad_words": values.get("CHECK_BSS_BAD_WORDS"),
            "data_check": "PASS" if "CHECK_DATA=PASS" in serial_text else "FAIL" if "CHECK_DATA=FAIL" in serial_text else None,
            "bss_check": "PASS" if "CHECK_BSS=PASS" in serial_text else "FAIL" if "CHECK_BSS=FAIL" in serial_text else None,
            "init_result": "PASS" if "INIT_RESULT=PASS" in serial_text else "FAIL" if "INIT_RESULT=FAIL" in serial_text else None,
        }
        records.append(record)

        check(len(vectors) == 16, f"{variant}: vector table has 16 words")
        check(record["vector_sp"] is not None, f"{variant}: vector SP captured")
        check(record["vector_reset"] is not None, f"{variant}: reset vector captured")

    by_name = {record["variant"]: record for record in records}
    correct = by_name["correct"]
    check(correct["vector_sp"] == correct["estack"], "correct: vector[0] == _estack")
    check(correct["estack"] == 0x20010000, "correct: _estack is RAM top 0x20010000")
    check(correct["estack"] % 8 == 0, "correct: initial SP is 8-byte aligned")
    check(correct["vector_reset"] == (correct["reset_handler"] | 1),
          "correct: vector[1] == Reset_Handler with Thumb bit set")
    check(correct["sdata"] == 0x20000000 and correct["edata"] == 0x2000000c,
          "correct: .data VMA range is 0x20000000..0x2000000c")
    check(correct["sbss"] == 0x2000000c and correct["ebss"] == 0x2000001c,
          "correct: .bss VMA range is 0x2000000c..0x2000001c")
    check(correct["sidata"] == 0x5f0 and correct["sidata"] % 4 == 0,
          "correct: .data LMA is aligned at 0x5f0")
    check(correct["data_bad_words"] == 0 and correct["bss_bad_words"] == 0,
          "correct: all data and bss runtime words pass")
    check(correct["status"] == "MARKER RUN_DONE", "correct: QEMU reached RUN_DONE")

    map_text = (RESULTS / "correct.map").read_text(encoding="utf-8")
    data_map = re.search(
        r"^\.data\s+(0x[0-9a-f]+)\s+(0x[0-9a-f]+)\s+load address\s+(0x[0-9a-f]+)",
        map_text,
        re.MULTILINE,
    )
    check(data_map is not None, "correct: map contains .data VMA/size/LMA line")
    if data_map:
        vma, size, lma = (int(value, 16) for value in data_map.groups())
        check(vma == correct["sdata"] and size == correct["edata"] - correct["sdata"],
              "correct: map .data VMA and size agree with symbols")
        check(lma == correct["sidata"], "correct: map .data LMA agrees with _sidata")

    bad_sp = by_name["bad-sp"]
    check(bad_sp["vector_sp"] == 0x20000000, "bad-sp: vector[0] intentionally points to RAM bottom")
    check(bad_sp["status"] == "MARKER HARDFAULT" and bad_sp["hardfault_seen"],
          "bad-sp: HardFault handler printed and was detected")
    check(not bad_sp["main_reached"], "bad-sp: main never reached its completion marker")
    bad_sp_trace = (RESULTS / "bad-sp-qemu-trace.log").read_text(encoding="utf-8")
    check("BFSR.STKERR" in bad_sp_trace, "bad-sp: QEMU trace records exception stacking STKERR")

    reset_even = by_name["reset-even"]
    check(reset_even["vector_reset"] == 0x40 and reset_even["vector_reset"] & 1 == 0,
          "reset-even: vector[1] is exact even address 0x40")
    check(reset_even["status"] == "MARKER HARDFAULT" and reset_even["hardfault_seen"],
          "reset-even: invalid Thumb entry reaches HardFault handler")
    check(not reset_even["main_reached"], "reset-even: Reset_Handler body never runs")
    even_trace = (RESULTS / "reset-even-qemu-trace.log").read_text(encoding="utf-8")
    check("INVSTATE UsageFault" in even_trace, "reset-even: QEMU trace records INVSTATE UsageFault")

    reset_wrong = by_name["reset-wrong"]
    check(reset_wrong["vector_reset"] == (reset_wrong["default_handler"] | 1),
          "reset-wrong: vector[1] points to Default_Handler")
    check(reset_wrong["status"] == "MARKER DEFAULT_HANDLER" and reset_wrong["default_seen"],
          "reset-wrong: Default_Handler printed and was detected")
    check(not reset_wrong["main_reached"], "reset-wrong: main never starts")

    no_data = by_name["no-data"]
    check(no_data["main_reached"] and no_data["data_bad_words"] == 3,
          "no-data: main runs and all three initialized data words are stale")
    check(no_data["bss_bad_words"] == 0 and no_data["init_result"] == "FAIL",
          "no-data: bss clearing still works and overall init check fails")

    no_bss = by_name["no-bss"]
    check(no_bss["main_reached"] and no_bss["data_bad_words"] == 0,
          "no-bss: .data copying still works")
    check(no_bss["bss_bad_words"] == 4 and no_bss["init_result"] == "FAIL",
          "no-bss: bss_a plus three array words remain stale and check fails")

    failed = [item for item in checks if not item["ok"]]
    (RESULTS / "summary.json").write_text(
        json.dumps({"variants": records, "checks": checks}, indent=2) + "\n",
        encoding="utf-8",
    )
    with (RESULTS / "summary.csv").open("w", encoding="utf-8", newline="") as output:
        writer = csv.DictWriter(output, fieldnames=list(records[0].keys()))
        writer.writeheader()
        writer.writerows(records)

    lines = []
    for item in checks:
        lines.append(f"{'PASS' if item['ok'] else 'FAIL'} {item['message']}")
    lines.append(f"CHECKS_TOTAL={len(checks)} CHECKS_FAILED={len(failed)}")
    (RESULTS / "checks.txt").write_text("\n".join(lines) + "\n", encoding="utf-8")

    print("variant       vector_sp    reset_entry  status                 lines data_bad bss_bad")
    for record in records:
        print(
            f"{record['variant']:<13} "
            f"0x{record['vector_sp'] or 0:08x}   "
            f"0x{record['vector_reset'] or 0:08x}   "
            f"{record['status']:<22} "
            f"{record['serial_nonempty_lines']:>5} "
            f"{str(record['data_bad_words']):>8} "
            f"{str(record['bss_bad_words']):>7}"
        )
    print(f"CHECKS_TOTAL={len(checks)} CHECKS_FAILED={len(failed)}")
    for item in failed:
        print(f"FAIL {item['message']}")
    return 1 if failed else 0


if __name__ == "__main__":
    raise SystemExit(main())
