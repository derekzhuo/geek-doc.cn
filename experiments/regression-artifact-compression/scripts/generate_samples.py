#!/usr/bin/env python3
"""生成确定性的回归日志和简化二进制波形记录，并记录 SHA-256。"""

import argparse
import hashlib
import json
import random
import struct
from pathlib import Path

MIB = 1024 * 1024


def sha256_file(path: Path) -> str:
    digest = hashlib.sha256()
    with path.open("rb") as handle:
        for block in iter(lambda: handle.read(1024 * 1024), b""):
            digest.update(block)
    return digest.hexdigest()


def write_repetitive_log(path: Path, lines: int) -> None:
    tests = [
        "cpu_reset", "uart_loopback", "spi_fifo", "axi_burst",
        "timer_irq", "dma_sg", "gpio_debounce", "i2c_scan",
    ]
    with path.open("w", encoding="utf-8", newline="\n") as handle:
        for i in range(lines):
            test = tests[i % len(tests)]
            cycle = i % 20000
            seed = 20261217 + (i // len(tests)) % 32
            status = "FAIL" if i % 8191 == 0 else "PASS"
            handle.write(
                f"ts_ns={i * 10000:012d} test={test:<14} cycle={cycle:05d} "
                f"seed={seed} status={status} expected=0x{(i % 256):02x} "
                f"actual=0x{(i % 256):02x} queue=0 worker={i % 4} "
                "msg=scoreboard transaction completed\n"
            )


def write_irregular_log(path: Path, lines: int) -> None:
    rng = random.Random(44044)
    tests = ["noc_route", "ddr_ctrl", "pcie_cfg", "eth_mac", "usb_dma"]
    operations = ["read", "write", "fetch", "commit", "flush"]
    with path.open("w", encoding="utf-8", newline="\n") as handle:
        for i in range(lines):
            test = rng.choice(tests)
            operation = rng.choice(operations)
            txn = rng.getrandbits(64)
            payload = rng.getrandbits(32)
            latency = rng.randrange(20, 900000)
            status = "FAIL" if rng.randrange(997) == 0 else "PASS"
            handle.write(
                f"ts_ns={i * 10007:012d} txn=0x{txn:016x} "
                f"test={test} op={operation} status={status} "
                f"latency_ns={latency} payload=0x{payload:08x} "
                f"resp=0x{rng.getrandbits(16):04x} retry={rng.randrange(4)} "
                f"path=regression/{test}/seed-{rng.randrange(128)}\n"
            )


def write_binary_trace(path: Path, records: int) -> None:
    rng = random.Random(44045)
    header = struct.pack("<8sIIQ", b"GDBIN001", 1, records, 24)
    with path.open("wb") as handle:
        handle.write(header)
        for i in range(records):
            timestamp = i * 10
            signal = i % 32
            if i % 8 == 0:
                value = rng.getrandbits(64)
            else:
                value = ((i * 2654435761) ^ (i >> 3)) & 0xFFFFFFFF
            handle.write(struct.pack("<Q I 4s Q", timestamp, signal, b"\0" * 4, value))


def main() -> None:
    parser = argparse.ArgumentParser()
    parser.add_argument("--work", required=True, type=Path)
    parser.add_argument("--manifest", required=True, type=Path)
    parser.add_argument("--log-lines", type=int, default=65536)
    parser.add_argument("--binary-records", type=int, default=524288)
    args = parser.parse_args()

    if args.log_lines <= 0 or args.binary_records <= 0:
        parser.error("line and record counts must be positive")
    args.work.mkdir(parents=True, exist_ok=True)
    samples = [
        ("repetitive-text", "repetitive.log", "高重复回归日志",
         lambda p: write_repetitive_log(p, args.log_lines)),
        ("irregular-text", "irregular.log", "较不规则的事件日志",
         lambda p: write_irregular_log(p, args.log_lines)),
        ("binary-trace", "trace.gdbin", "简化二进制波形记录，不是 VCD/FST",
         lambda p: write_binary_trace(p, args.binary_records)),
    ]
    entries = []
    for group, filename, role, writer in samples:
        path = args.work / filename
        writer(path)
        entry = {
            "group": group,
            "filename": filename,
            "role": role,
            "bytes": path.stat().st_size,
            "sha256": sha256_file(path),
        }
        entries.append(entry)
        print(f"INPUT group={group} bytes={entry['bytes']} sha256={entry['sha256']}")

    manifest = {
        "format_version": 1,
        "generator": "generate_samples.py",
        "parameters": {
            "log_lines": args.log_lines,
            "binary_records": args.binary_records,
            "binary_record_bytes": 24,
        },
        "samples": entries,
    }
    args.manifest.parent.mkdir(parents=True, exist_ok=True)
    args.manifest.write_text(json.dumps(manifest, ensure_ascii=False, indent=2) + "\n", encoding="utf-8")


if __name__ == "__main__":
    main()
