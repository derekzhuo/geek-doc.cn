#!/usr/bin/env python3
import csv
import json
import re
from pathlib import Path

ROOT = Path(__file__).resolve().parent
RESULTS = ROOT / "results"
MODES = ("normal", "near", "overflow")


def parse_hex(text):
    return int(text, 16)


def parse_qemu(mode):
    text = (RESULTS / f"{mode}-qemu.log").read_text(encoding="utf-8")
    values = {}
    for line in text.splitlines():
        match = re.search(r"STACK_SIZE (0x[0-9a-f]+)", line)
        if match:
            values["stack_size"] = parse_hex(match.group(1))
        match = re.search(r"WATERMARK point=after_probe free_bytes=(0x[0-9a-f]+)", line)
        if match:
            values["free_bytes"] = parse_hex(match.group(1))
        match = re.search(r"WATERMARK point=after_probe used_inside=(0x[0-9a-f]+)", line)
        if match:
            values["used_inside"] = parse_hex(match.group(1))
        match = re.search(r"PEAK_SPAN (0x[0-9a-f]+)", line)
        if match:
            values["peak_span"] = parse_hex(match.group(1))
        match = re.search(r"PEAK_BEYOND_START (0x[0-9a-f]+)", line)
        if match:
            values["peak_beyond_start"] = parse_hex(match.group(1))
        match = re.search(
            r"GUARD_CHECK poll=(\d+) changed_words=(\d+) "
            r"first_hit_index=(\d+) first_hit_addr=(\S+) first_hit_value=(\S+)",
            line,
        )
        if match:
            values["guard_poll"] = int(match.group(1))
            values["guard_changed_words"] = int(match.group(2))
            values["guard_first_hit_index"] = int(match.group(3))
            values["guard_first_hit_addr"] = match.group(4)
            values["guard_first_hit_value"] = match.group(5)
        if "HARDFAULT no" in line:
            values["hardfault"] = "no"
        elif "HARDFAULT" in line:
            values["hardfault"] = "yes"
    return values


def parse_su(mode):
    frames = {}
    for line in (RESULTS / f"{mode}.su").read_text(encoding="utf-8").splitlines():
        fields = line.split()
        if len(fields) < 3:
            continue
        location, size, kind = fields[0], fields[1], fields[2]
        function = location.rsplit(":", 1)[-1]
        frames[function] = {"bytes": int(size), "kind": kind, "location": location}
    return frames


def main():
    rows = []
    detailed = {}
    for mode in MODES:
        qemu = parse_qemu(mode)
        frames = parse_su(mode)
        chain = ["main", "probe_work"]
        missing = [name for name in chain if name not in frames]
        if missing:
            raise SystemExit(f"{mode}: missing .su functions: {', '.join(missing)}")
        static_bytes = sum(frames[name]["bytes"] for name in chain)
        row = {
            "mode": mode,
            "probe_bytes": frames["probe_work"]["bytes"],
            "main_bytes": frames["main"]["bytes"],
            "static_chain_bytes": static_bytes,
            **qemu,
        }
        row["used_percent"] = round(100.0 * row["used_inside"] / row["stack_size"], 1)
        row["free_percent"] = round(100.0 * row["free_bytes"] / row["stack_size"], 1)
        rows.append(row)
        detailed[mode] = {"row": row, "frames": frames}

    with (RESULTS / "summary.csv").open("w", newline="", encoding="utf-8") as output:
        writer = csv.DictWriter(output, fieldnames=list(rows[0]))
        writer.writeheader()
        writer.writerows(rows)
    (RESULTS / "summary.json").write_text(
        json.dumps(detailed, indent=2, ensure_ascii=False) + "\n", encoding="utf-8"
    )

    print("mode      probe_su  main_su  static  peak_span  sentinel_used  free  guard_words  hardfault")
    for row in rows:
        print(
            f"{row['mode']:<9} {row['probe_bytes']:>9} {row['main_bytes']:>8} "
            f"{row['static_chain_bytes']:>7} {row['peak_span']:>10} "
            f"{row['used_inside']:>13} {row['free_bytes']:>5} "
            f"{row.get('guard_changed_words', '?'):>11} {row.get('hardfault', '?')}"
        )


if __name__ == "__main__":
    main()
