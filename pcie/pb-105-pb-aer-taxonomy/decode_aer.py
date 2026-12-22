#!/usr/bin/env python3
"""Decode raw AER register evidence captured by aer_probe.py.

The bit positions and register offsets follow Linux 6.8 UAPI
include/uapi/linux/pci_regs.h (Ubuntu linux-libc-dev 6.8.0-146.146 in the
collection environment).  This script never invokes setpci or writes config
space; it only parses an existing guest log.
"""

import argparse
from collections import defaultdict
import re
import sys

from aer_probe import REG_NAMES, source_id

UNC_BITS = [
    (0x00000001, "UND", "Undefined"),
    (0x00000002, "BIT1", "reserved"),
    (0x00000004, "BIT2", "reserved"),
    (0x00000008, "BIT3", "reserved"),
    (0x00000010, "DLP", "Data Link Protocol"),
    (0x00000020, "SURPDN", "Surprise Down"),
    (0x00000040, "BIT6", "reserved"),
    (0x00000080, "BIT7", "reserved"),
    (0x00000100, "BIT8", "reserved"),
    (0x00000200, "BIT9", "reserved"),
    (0x00000400, "BIT10", "reserved"),
    (0x00000800, "BIT11", "reserved"),
    (0x00001000, "POISON_TLP", "Poisoned TLP"),
    (0x00002000, "FCP", "Flow Control Protocol"),
    (0x00004000, "COMP_TIME", "Completion Timeout"),
    (0x00008000, "COMP_ABORT", "Completer Abort"),
    (0x00010000, "UNX_COMP", "Unexpected Completion"),
    (0x00020000, "RX_OVER", "Receiver Overflow"),
    (0x00040000, "MALF_TLP", "Malformed TLP"),
    (0x00080000, "ECRC", "ECRC Error"),
    (0x00100000, "UNSUP", "Unsupported Request"),
    (0x00200000, "ACSV", "ACS Violation"),
    (0x00400000, "INTN", "Internal Error"),
    (0x00800000, "MCBTLP", "MC Blocked TLP"),
    (0x01000000, "ATOMEG", "Atomic Egress Blocked"),
    (0x02000000, "TLPPRE", "TLP Prefix Blocked"),
]

COR_BITS = [
    (0x00000001, "RCVR", "Receiver Error"),
    (0x00000002, "BIT1", "reserved"),
    (0x00000004, "BIT2", "reserved"),
    (0x00000008, "BIT3", "reserved"),
    (0x00000010, "BIT4", "reserved"),
    (0x00000020, "BIT5", "reserved"),
    (0x00000040, "BAD_TLP", "Bad TLP"),
    (0x00000080, "BAD_DLLP", "Bad DLLP"),
    (0x00000100, "REP_ROLL", "REPLAY_NUM Rollover"),
    (0x00000200, "BIT9", "reserved"),
    (0x00000400, "BIT10", "reserved"),
    (0x00000800, "BIT11", "reserved"),
    (0x00001000, "REP_TIMER", "Replay Timer Timeout"),
    (0x00002000, "ADV_NFAT", "Advisory Non-Fatal"),
    (0x00004000, "INTERNAL", "Corrected Internal Error"),
    (0x00008000, "LOG_OVER", "Header Log Overflow"),
]

DEVCTL_BITS = [
    (0x0001, "CERE", "Correctable Error Reporting Enable"),
    (0x0002, "NFERE", "Non-Fatal Error Reporting Enable"),
    (0x0004, "FERE", "Fatal Error Reporting Enable"),
    (0x0008, "URRE", "Unsupported Request Reporting Enable"),
]

DEVSTA_BITS = [
    (0x0001, "CED", "Correctable Error Detected"),
    (0x0002, "NFED", "Non-Fatal Error Detected"),
    (0x0004, "FED", "Fatal Error Detected"),
    (0x0008, "URD", "Unsupported Request Detected"),
]

ROOT_CMD_BITS = [
    (0x1, "COR_EN", "ERR_COR reporting enable"),
    (0x2, "NONFATAL_EN", "ERR_NONFATAL reporting enable"),
    (0x4, "FATAL_EN", "ERR_FATAL reporting enable"),
]

ROOT_STA_BITS = [
    (0x01, "COR_RCV", "ERR_COR received"),
    (0x02, "MULTI_COR_RCV", "multiple ERR_COR"),
    (0x04, "UNCOR_RCV", "ERR_FATAL/NONFATAL received"),
    (0x08, "MULTI_UNCOR_RCV", "multiple FATAL/NONFATAL"),
    (0x10, "FIRST_FATAL", "first uncorrectable error was fatal"),
    (0x20, "NONFATAL_RCV", "ERR_NONFATAL received"),
    (0x40, "FATAL_RCV", "ERR_FATAL received"),
]


def bits(value, definitions):
    return [name for mask, name, _ in definitions if value & mask]


def parse_log(path):
    functions = {}
    devices = defaultdict(dict)
    sysfs = defaultdict(list)
    lspci = defaultdict(list)
    current_lspci = None
    in_lspci = False
    probe_end = False

    func_re = re.compile(r"^PCI_FUNC (\S+) (.*)$")
    aer_re = re.compile(r"^AER_DEVICE (\S+) (.*)$")
    reg_re = re.compile(r"^AER_REG (\S+) (.*)$")
    kv_re = re.compile(r"(\w+)=([^\s]+)")

    with open(path, encoding="utf-8", errors="replace") as source:
        for raw in source:
            line = raw.rstrip("\r\n")
            if line.startswith("$ lspci -D -nnvvv"):
                in_lspci = True
                current_lspci = None
                continue
            if in_lspci and line.startswith("$ /proc/interrupts"):
                in_lspci = False
            if in_lspci:
                header = re.match(
                    r"^([0-9a-f]{4}:[0-9a-f]{2}:[0-9a-f]{2}\.[0-7])\s", line
                )
                if header:
                    current_lspci = header.group(1)
                if current_lspci and (
                    "Advanced Error Reporting" in line
                    or re.match(r"^\s+(UESta|UEMsk|UESvrt|CESta|CEMsk|AERCap|RootCtl|RootSta|HeaderLog):", line)
                    or re.match(r"^\s+(MultHdrRec|ECRCGen|ECRCChk)", line)
                ):
                    lspci[current_lspci].append(line.strip())

            match = func_re.match(line)
            if match:
                bdf_token, rest = match.groups()
                bdf = bdf_token.split("=", 1)[-1]
                functions[bdf] = dict(kv_re.findall(rest))
                continue
            match = aer_re.match(line)
            if match:
                bdf_token, rest = match.groups()
                bdf = bdf_token.split("=", 1)[-1]
                devices[bdf]["info"] = dict(kv_re.findall(rest))
                continue
            match = reg_re.match(line)
            if match:
                bdf_token, rest = match.groups()
                bdf = bdf_token.split("=", 1)[-1]
                fields = dict(kv_re.findall(rest))
                rel = int(fields["rel"], 16)
                devices[bdf][rel] = fields
                continue
            if line.startswith("AER_SYSFS_VALUE "):
                parts = line.split(" ", 3)
                if len(parts) == 4:
                    _, bdf, file_field, value_field = parts
                    name = file_field.split("=", 1)[1]
                    value = value_field.split("=", 1)[1]
                    try:
                        import json
                        value = json.loads(value)
                    except Exception:
                        pass
                    sysfs[bdf].append((name, value))
            if line == "PCI_PROBE_END":
                probe_end = True
    return functions, devices, sysfs, lspci, probe_end


def fmt_set_bits(value, definitions):
    names = bits(value, definitions)
    return ",".join(names) if names else "-"


def main():
    parser = argparse.ArgumentParser()
    parser.add_argument("--guest-log", required=True)
    parser.add_argument("--output", required=True)
    args = parser.parse_args()

    functions, devices, sysfs, lspci, probe_end = parse_log(args.guest_log)
    lines = []
    lines.append("AER register decode; offsets relative to AER extended capability")
    lines.append("bit definitions: Linux 6.8 UAPI pci_regs.h (Ubuntu 6.8.0-146.146)")
    lines.append(f"pci_functions={len(functions)} aer_devices={len(devices)} probe_end={probe_end}")

    mismatches = 0
    unreadable = 0
    lspci_missing = 0
    reg_count = 0

    for bdf in sorted(devices):
        info = devices[bdf].get("info", {})
        func = functions.get(bdf, {})
        port = info.get("port", func.get("port", "unknown"))
        aer = info.get("aer", "?")
        lines.append("")
        lines.append("=" * 78)
        lines.append(
            f"DEVICE bdf={bdf} port={port} aer={aer} "
            f"vendor={func.get('vendor', '?')} device={func.get('device', '?')} "
            f"driver={func.get('driver', '?')}"
        )
        devctl = func.get("devctl")
        devsta = func.get("devsta")
        if devctl and devctl != "none":
            value = int(devctl, 16)
            lines.append(
                f"PCIe_DEVCTL raw=0x{value:04x} enabled=[{fmt_set_bits(value, DEVCTL_BITS)}] "
                "(CERE/NFERE/FERE/URRE are per-function reporting enables)"
            )
        if devsta and devsta != "none":
            value = int(devsta, 16)
            lines.append(
                f"PCIe_DEVSTA raw=0x{value:04x} detected=[{fmt_set_bits(value, DEVSTA_BITS)}]"
            )

        def reg(rel):
            return devices[bdf].get(rel)

        def value(rel):
            entry = reg(rel)
            if not entry or not entry.get("value", "").startswith("0x"):
                return None
            return int(entry["value"], 16)

        for rel, name in REG_NAMES.items():
            entry = reg(rel)
            if not entry:
                continue
            reg_count += 1
            if entry.get("match") == "no":
                mismatches += 1
            if not entry.get("value", "").startswith("0x"):
                unreadable += 1

        uncor_status = value(0x04)
        uncor_mask = value(0x08)
        uncor_sever = value(0x0C)
        if None not in (uncor_status, uncor_mask, uncor_sever):
            lines.append("")
            lines.append("UNCORRECTABLE: severity 1=fatal, 0=non-fatal; mask 1=masked from ERR reporting")
            lines.append("bit       name           status mask severity meaning")
            for mask, name, meaning in UNC_BITS:
                bit = f"0x{mask:08x}"
                lines.append(
                    f"{bit}  {name:<14} "
                    f"{1 if uncor_status & mask else 0}      "
                    f"{1 if uncor_mask & mask else 0}    "
                    f"{'fatal' if uncor_sever & mask else 'nonfatal':<8} {meaning}"
                )

        cor_status = value(0x10)
        cor_mask = value(0x14)
        if None not in (cor_status, cor_mask):
            lines.append("")
            lines.append("CORRECTABLE: mask 1=masked from ERR_COR reporting; status is W1C in hardware")
            lines.append("bit       name           status mask meaning")
            for mask, name, meaning in COR_BITS:
                lines.append(
                    f"0x{mask:08x}  {name:<14} "
                    f"{1 if cor_status & mask else 0}      "
                    f"{1 if cor_mask & mask else 0}    {meaning}"
                )

        cap = value(0x18)
        if cap is not None:
            lines.append("")
            lines.append(
                f"AER_CAP_CONTROL raw=0x{cap:08x} first_error_pointer={cap & 0x1f} "
                f"ecrc_gen_capable={1 if cap & 0x20 else 0} "
                f"ecrc_gen_enabled={1 if cap & 0x40 else 0} "
                f"ecrc_check_capable={1 if cap & 0x80 else 0} "
                f"ecrc_check_enabled={1 if cap & 0x100 else 0} "
                f"mult_hdr_capable={1 if cap & 0x200 else 0} "
                f"mult_hdr_enabled={1 if cap & 0x400 else 0} "
                f"tlp_prefix_log_present={1 if cap & 0x800 else 0} "
                f"completion_timeout_prefix_header_log_capable={1 if cap & 0x1000 else 0} "
                f"reserved_upper_bits=0x{cap & 0xffffe000:08x}"
            )

        header = [value(off) for off in (0x1C, 0x20, 0x24, 0x28)]
        if all(item is not None for item in header):
            lines.append(
                "HEADER_LOG " + " ".join(f"0x{item:08x}" for item in header)
                + " (captured error TLP header; all zero means no logged header in this baseline)"
            )

        if port in ("root-port", "rc-event-collector"):
            root_cmd = value(0x2C)
            root_sta = value(0x30)
            source = value(0x34)
            if root_cmd is not None:
                lines.append(
                    f"ROOT_COMMAND raw=0x{root_cmd:08x} enabled=[{fmt_set_bits(root_cmd, ROOT_CMD_BITS)}]"
                )
            if root_sta is not None:
                lines.append(
                    f"ROOT_STATUS raw=0x{root_sta:08x} flags=[{fmt_set_bits(root_sta, ROOT_STA_BITS)}] "
                    f"aer_irq_vector={(root_sta >> 27) & 0x1f}"
                )
            if source is not None:
                cor_id = source & 0xFFFF
                unc_id = (source >> 16) & 0xFFFF
                lines.append(
                    f"ERR_SOURCE_ID raw=0x{source:08x} correctable=0x{cor_id:04x}({source_id(cor_id)}) "
                    f"uncorrectable=0x{unc_id:04x}({source_id(unc_id)})"
                )
        else:
            lines.append("ROOT_REGISTERS: offsets 0x2c-0x34 exist in the raw dump but are root-port scope; not decoded for this port type")

        prefix = [value(off) for off in (0x38, 0x3C, 0x40, 0x44)]
        if all(item is not None for item in prefix):
            lines.append("TLP_PREFIX_LOG_RAW " + " ".join(f"0x{item:08x}" for item in prefix))

        if sysfs[bdf]:
            lines.append("SYSFS_AER_COUNTERS")
            for name, content in sysfs[bdf]:
                lines.append(f"  {name}: {content}")

        if lspci[bdf]:
            lines.append("LSPCI_AER_STANZA")
            for item in lspci[bdf]:
                lines.append("  " + item)
        else:
            lspci_missing += 1
            lines.append("LSPCI_AER_STANZA: not found in captured lspci -D -nnvvv")

    lines.append("")
    lines.append(
        f"RESULT aer_devices={len(devices)} registers={reg_count} "
        f"setpci_mismatch={mismatches} unreadable={unreadable} "
        f"lspci_stanza_missing={lspci_missing} probe_end={'yes' if probe_end else 'no'}"
    )
    if not devices:
        lines.append("RESULT_NOTE no AER extended capability was found; see CAP_LIST for capability boundaries")

    with open(args.output, "w", encoding="utf-8") as target:
        target.write("\n".join(lines) + "\n")

    print("\n".join(lines[-3:]))
    if not probe_end:
        return 1
    if mismatches or unreadable:
        return 1
    return 0


if __name__ == "__main__":
    sys.exit(main())
