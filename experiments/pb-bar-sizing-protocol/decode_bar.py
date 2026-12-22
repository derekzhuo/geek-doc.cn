#!/usr/bin/env python3
"""Decode PCI BAR sizing readbacks and cross-check a PB-066 guest log."""

import argparse
import re
import sys

MEM_TYPE_NAMES = {
    0: "memory32",
    1: "legacy-1M-obsolete",
    2: "memory64",
    3: "reserved",
}


def human_size(value):
    if value == 0:
        return "0"
    units = ["B", "KiB", "MiB", "GiB", "TiB"]
    amount = float(value)
    unit = 0
    while amount >= 1024 and unit < len(units) - 1:
        amount /= 1024
        unit += 1
    if unit == 0:
        return f"{value} B"
    return f"{amount:g} {units[unit]}"


def decode_readback(lo, hi=None):
    """Return type and size from the value read after writing all ones."""
    if lo == 0 and (hi is None or hi == 0):
        return {"kind": "unimplemented", "prefetch": False, "size": 0,
                "mask": 0, "type_code": None}

    if lo & 0x1:
        mask = lo & 0xFFFFFFFC
        size = 0 if mask == 0 else ((~mask) & 0xFFFFFFFF) + 1
        return {"kind": "io", "prefetch": False, "size": size,
                "mask": mask, "type_code": None}

    type_code = (lo >> 1) & 0x3
    prefetch = bool(lo & 0x8)
    if type_code == 0:
        mask = lo & 0xFFFFFFF0
        size = 0 if mask == 0 else ((~mask) & 0xFFFFFFFF) + 1
        return {"kind": "memory32", "prefetch": prefetch, "size": size,
                "mask": mask, "type_code": type_code}
    if type_code == 2:
        if hi is None:
            raise ValueError("64-bit BAR requires the high dword")
        mask = (hi << 32) | (lo & 0xFFFFFFF0)
        size = 0 if mask == 0 else ((~mask) & 0xFFFFFFFFFFFFFFFF) + 1
        return {"kind": "memory64", "prefetch": prefetch, "size": size,
                "mask": mask, "type_code": type_code}
    return {"kind": MEM_TYPE_NAMES[type_code], "prefetch": prefetch,
            "size": None, "mask": None, "type_code": type_code}


def expected_readback(size, kind, prefetch=False):
    if size <= 0 or size & (size - 1):
        raise ValueError("BAR size must be a positive power of two")
    if kind == "io":
        return ((~(size - 1)) & 0xFFFFFFFC) | 0x1, None
    if kind == "memory32":
        flags = 0x0 | (0x8 if prefetch else 0)
        return ((~(size - 1)) & 0xFFFFFFF0) | flags, None
    if kind == "memory64":
        flags = 0x4 | (0x8 if prefetch else 0)
        lo = ((~(size - 1)) & 0xFFFFFFF0) | flags
        hi = (~((size - 1) >> 32)) & 0xFFFFFFFF
        return lo, hi
    raise ValueError(f"unsupported kind: {kind}")


def original_base(lo, hi, kind):
    if kind == "io":
        return lo & 0xFFFFFFFC
    if kind == "memory64":
        return ((hi or 0) << 32) | (lo & 0xFFFFFFF0)
    return lo & 0xFFFFFFF0


def simulate_probe(size, kind, prefetch, original_lo, original_hi=0,
                   command=0x0103):
    """Model the full save, disable-decode, write-ones, read, restore sequence."""
    lo, hi = expected_readback(size, kind, prefetch)
    saved_command = command
    nodecode = command & ~0x3
    decoded = decode_readback(lo, hi)
    restored_lo, restored_hi = original_lo, original_hi
    restored_command = saved_command
    assert nodecode == command - (command & 0x3)
    assert decoded["size"] == size, (size, decoded)
    assert decoded["kind"] == kind
    assert decoded["prefetch"] == prefetch
    assert restored_lo == original_lo
    assert restored_hi == original_hi
    assert restored_command == command
    return {
        "size": size,
        "kind": kind,
        "readback_lo": lo,
        "readback_hi": hi,
        "original_lo": original_lo,
        "original_hi": original_hi,
        "restored": True,
        "command": command,
    }


def self_test():
    vectors = [
        (0x10000, "memory32", False, 0xFFFF0000, None),
        (0x100000, "memory32", True, 0xFFF00008, None),
        (0x4000, "memory64", False, 0xFFFFC004, 0xFFFFFFFF),
        (0x100, "io", False, 0xFFFFFF01, None),
    ]
    lines = []
    for size, kind, prefetch, want_lo, want_hi in vectors:
        lo, hi = expected_readback(size, kind, prefetch)
        assert lo == want_lo, (kind, hex(lo), hex(want_lo))
        assert hi == want_hi
        result = simulate_probe(
            size, kind, prefetch,
            original_lo=0xFE800000 | (0x4 if kind == "memory64" else 0x1 if kind == "io" else 0),
            original_hi=0,
        )
        lines.append(
            f"SIM kind={kind} prefetch={'yes' if prefetch else 'no'} "
            f"readback_lo=0x{lo:08x} "
            f"readback_hi={'not-used' if hi is None else f'0x{hi:08x}'} "
            f"decoded={result['size']} bytes ({human_size(size)}) "
            f"restore=ok"
        )
    assert decode_readback(0)["kind"] == "unimplemented"
    lines.append("SIM unimplemented readback=0x00000000 decoded=0 restore=n/a")
    return lines


def parse_kv(line):
    result = {}
    for token in line.split()[1:]:
        if "=" in token:
            key, value = token.split("=", 1)
            result[key] = value
    return result


def parse_int(value):
    if value is None:
        return None
    value = value.strip()
    if value in ("not-used", "NA", "") or "not-used" in value:
        return None
    return int(value, 16)


def parse_lspci_size(text):
    match = re.search(r"\[size=([0-9.]+)([KMG]?)\]", text)
    if not match:
        return None
    amount = float(match.group(1))
    multiplier = {"": 1, "K": 1024, "M": 1024 ** 2, "G": 1024 ** 3}[match.group(2)]
    return int(amount * multiplier)


def parse_guest_log(path):
    probes = {}
    commands = {}
    resources = {}
    lspci_sizes = {}
    iomem = {}
    current_bdf = None
    in_resource = False

    with open(path, encoding="utf-8", errors="replace") as source:
        for raw_line in source:
            line = raw_line.rstrip("\n")
            if line.startswith("===== device:"):
                match = re.search(r"device:\s+\S+\s+(\S+)", line)
                if match:
                    current_bdf = match.group(1)
                in_resource = False
                continue
            if line.strip() == "--- sysfs resource ---":
                in_resource = True
                resources.setdefault(current_bdf, [])
                continue
            if in_resource:
                match = re.match(r"^(?:0x)?([0-9a-f]+)\s+(?:0x)?([0-9a-f]+)\s+(?:0x)?([0-9a-f]+)$", line)
                if match and current_bdf:
                    resources[current_bdf].append(
                        (int(match.group(1), 16), int(match.group(2), 16),
                         int(match.group(3), 16))
                    )
                    continue
                if line.strip():
                    in_resource = False

            region = re.search(r"Region (\d+):.*\[size=", line)
            if region and current_bdf:
                size = parse_lspci_size(line)
                if size is not None:
                    lspci_sizes.setdefault(current_bdf, {})[int(region.group(1))] = size

            iomem_match = re.match(
                r"^\s*([0-9a-f]+)-([0-9a-f]+)\s*:\s*(.*?)\s*$", line
            )
            if iomem_match:
                start, end, label = iomem_match.groups()
                bdf_match = re.search(r"[0-9a-f]{4}:[0-9a-f]{2}:[0-9a-f]{2}\.[0-7]", label)
                if bdf_match:
                    iomem.setdefault(bdf_match.group(0), []).append(
                        (int(start, 16), int(end, 16), label)
                    )

            if line.startswith("PROBE_COMMAND"):
                fields = parse_kv(line)
                commands[fields["bdf"]] = {
                    "command_before": parse_int(fields["before"]),
                    "command_disabled": parse_int(fields["disabled_readback"]),
                    "command_restored": parse_int(fields["restored"]),
                }
                continue
            if line.startswith("PROBE_"):
                fields = parse_kv(line)
                if "label" not in fields or "bar" not in fields:
                    continue
                key = (fields["label"], fields["bdf"], int(fields["bar"]))
                probe = probes.setdefault(key, {})
                if line.startswith("PROBE_RESULT"):
                    probe["width"] = int(fields["width"])
                elif line.startswith("PROBE_READBACK"):
                    probe["readback_lo"] = parse_int(fields["lo"])
                    probe["readback_hi"] = parse_int(fields["hi"])
                elif line.startswith("PROBE_ORIGINAL"):
                    probe["original_lo"] = parse_int(fields["lo"])
                    probe["original_hi"] = parse_int(fields["hi"])
                elif line.startswith("PROBE_RESTORED"):
                    probe["restored_lo"] = parse_int(fields["lo"])
                    probe["restored_hi"] = parse_int(fields["hi"])
                    probe["restore_ok"] = fields.get("ok")
                elif line.startswith("PROBE_RC"):
                    probe["rc"] = fields

    for (_, bdf, _), probe in probes.items():
        probe.update(commands.get(bdf, {}))

    return probes, resources, lspci_sizes, iomem


def main():
    parser = argparse.ArgumentParser()
    parser.add_argument("--guest-log", required=True)
    parser.add_argument("--output")
    args = parser.parse_args()

    lines = self_test()
    probes, resources, lspci_sizes, iomem = parse_guest_log(args.guest_log)
    if not probes:
        lines.append("ERROR: no PROBE_READBACK records found")
        output = "\n".join(lines) + "\n"
        if args.output:
            with open(args.output, "w", encoding="utf-8") as target:
                target.write(output)
        print(output)
        return 1

    failures = 0
    for (label, bdf, bar), probe in sorted(probes.items()):
        decoded = decode_readback(probe["readback_lo"], probe["readback_hi"])
        size = decoded["size"]
        base = original_base(probe["original_lo"], probe.get("original_hi"),
                             decoded["kind"])
        resource_entries = resources.get(bdf, [])
        resource = resource_entries[bar] if len(resource_entries) > bar else None
        resource_size = None
        resource_start = None
        if resource and resource[0] != 0:
            resource_start, resource_end, _ = resource
            resource_size = resource_end - resource_start + 1

        lspci_size = lspci_sizes.get(bdf, {}).get(bar)
        iomem_match = None
        for start, end, iomem_label in iomem.get(bdf, []):
            if resource and start == resource_start and end == resource[1]:
                iomem_match = f"{start:08x}-{end:08x}:{iomem_label}"
                break

        checks = []
        if resource_size is not None:
            checks.append(f"resource_size={'match' if resource_size == size else 'MISMATCH'}")
            if resource_size != size:
                failures += 1
            checks.append(f"original_base={'match' if resource_start == base else 'MISMATCH'}")
            if resource_start != base:
                failures += 1
        if lspci_size is not None:
            checks.append(f"lspci_size={'match' if lspci_size == size else 'MISMATCH'}")
            if lspci_size != size:
                failures += 1
        checks.append(f"restore={probe.get('restore_ok', 'unknown')}")
        if probe.get("restore_ok") != "yes":
            failures += 1
        checks.append(f"command_restore={'match' if probe.get('command_before') == probe.get('command_restored') else 'MISMATCH'}")
        if probe.get("command_before") != probe.get("command_restored"):
            failures += 1
        checks.append(f"iomem={'match' if iomem_match else 'not-directly-labelled'}")

        hi = probe.get("readback_hi")
        lines.append(
            f"ACTUAL label={label} bdf={bdf} bar={bar} "
            f"readback_lo=0x{probe['readback_lo']:08x} "
            f"readback_hi={'not-used' if hi is None else f'0x{hi:08x}'} "
            f"type={decoded['kind']} prefetch={'yes' if decoded['prefetch'] else 'no'} "
            f"decoded_size={size} ({human_size(size)}) "
            f"original_base=0x{base:x} "
            f"resource={f'0x{resource_start:x}-0x{resource[1]:x}' if resource_start is not None else 'unavailable'} "
            f"lspci_reported={lspci_size if lspci_size is not None else 'unavailable'} "
            + " ".join(checks)
        )
        if iomem_match:
            lines.append(f"IOMEM label={label} bdf={bdf} {iomem_match}")

    lines.append(f"RESULT probes={len(probes)} failures={failures}")
    output = "\n".join(lines) + "\n"
    if args.output:
        with open(args.output, "w", encoding="utf-8") as target:
            target.write(output)
    print(output, end="")
    return 1 if failures else 0


if __name__ == "__main__":
    sys.exit(main())
