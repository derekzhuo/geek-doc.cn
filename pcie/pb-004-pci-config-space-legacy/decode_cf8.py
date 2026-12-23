#!/usr/bin/env python3
"""Cross-check guest CF8/CFC reads against the QEMU pci_cfg_read trace window."""
import re
import sys

TRACE_RE = re.compile(
    r"^pci_cfg_read (\S+) ([0-9a-f]{2}):([0-9a-f]{1,2})\.([0-7]) "
    r"@0x([0-9a-f]+) -> 0x([0-9a-f]+)$"
)
SETPCI_RE = re.compile(
    r"^PB004_GUEST tool=setpci bdf=(\S+) reg=(\S+) value=(0x[0-9a-f]+)$"
)
PORT_RE = re.compile(
    r"^PB004_PORT seq=(\d+) mode=(\S+) bus=(\d+) dev=(\d+) fn=(\d+) "
    r"reg=(0x[0-9a-f]+) cf8=(0x[0-9a-f]+) rb=(0x[0-9a-f]+) val=(0x[0-9a-f]+)$"
)
ACC_RE = re.compile(
    r"^PB004_ACC seq=(\d+) width=(\d+) port=(0x[0-9a-f]+) "
    r"cf8=(0x[0-9a-f]+) rb=(0x[0-9a-f]+) val=(0x[0-9a-f]+)$"
)


def parse_bdf(text):
    bus_text, devfn = text.split(":")[-2:]
    dev, fn = devfn.split(".")
    return int(bus_text, 16), int(dev, 16), int(fn, 16)


def bdf_from_cf8(value):
    return ((value >> 16) & 0xFF, (value >> 11) & 0x1F, (value >> 8) & 0x07)


def main(path):
    trace = []
    setpci = []
    ports = []
    accs = []
    with open(path, "r", encoding="utf-8", errors="replace") as f:
        for line in f:
            line = line.rstrip("\n")
            m = TRACE_RE.match(line)
            if m:
                dev, bus, devn, fn, reg, val = m.groups()
                trace.append({
                    "dev": dev,
                    "bdf": (int(bus, 16), int(devn, 16), int(fn, 16)),
                    "reg": int(reg, 16),
                    "val": int(val, 16),
                    "line": line,
                })
                continue
            m = SETPCI_RE.match(line)
            if m:
                bdf, reg, val = m.groups()
                setpci.append({
                    "bdf": parse_bdf(bdf),
                    "reg": int(reg.split(".")[0], 16) & 0xFC,
                    "val": int(val, 16),
                    "line": line,
                })
                continue
            m = PORT_RE.match(line)
            if m:
                (seq, mode, bus, dev, fn, reg_req, cf8,
                 cf8_rb, val) = m.groups()
                ports.append({
                    "seq": seq,
                    "mode": mode,
                    "req_bdf": (int(bus), int(dev), int(fn)),
                    "reg_req": int(reg_req, 16),
                    "cf8": int(cf8, 16),
                    "cf8_rb": int(cf8_rb, 16),
                    "val": int(val, 16),
                    "line": line,
                })
                continue
            m = ACC_RE.match(line)
            if m:
                seq, width, port, cf8, cf8_rb, val = m.groups()
                accs.append({
                    "seq": seq,
                    "width": int(width),
                    "port": int(port, 16),
                    "cf8": int(cf8, 16),
                    "cf8_rb": int(cf8_rb, 16),
                    "val": int(val, 16),
                    "line": line,
                })

    expected = []
    for item in setpci:
        expected.append({
            "src": "setpci",
            "id": "setpci",
            "bdf": item["bdf"],
            "reg": item["reg"],
            "val": item["val"],
        })

    absent = []
    for p in ports:
        rb = p["cf8_rb"]
        enabled = bool(rb & 0x80000000)
        bdf_from_rb = bdf_from_cf8(rb)
        reg_from_rb = rb & 0xFF
        if p["mode"] == "disabled" or not enabled:
            absent.append((p["seq"], "latch bit31=0, cfc=0x%08x" % p["val"]))
            continue
        expected.append({
            "src": "port",
            "id": p["seq"],
            "bdf": bdf_from_rb,
            "reg": reg_from_rb,
            "val": p["val"],
        })

    for a in accs:
        rb = a["cf8_rb"]
        bdf_from_rb = bdf_from_cf8(rb)
        reg_from_port = 0 if a["port"] == 0xCFC else 2
        expected.append({
            "src": "acc",
            "id": a["seq"],
            "bdf": bdf_from_rb,
            "reg": reg_from_port,
            "val": a["val"],
        })

    failures = 0
    for i, exp in enumerate(expected):
        if i >= len(trace):
            print("PB004_MISSING idx=%d src=%s id=%s" % (i, exp["src"], exp["id"]))
            failures += 1
            continue
        got = trace[i]
        ok = (got["bdf"] == exp["bdf"] and got["reg"] == exp["reg"]
              and got["val"] == exp["val"])
        print("PB004_CHECK idx=%d src=%s id=%s bdf=%02x:%02x.%x reg=0x%02x "
              "val=0x%08x match=%s"
              % (i, exp["src"], exp["id"], exp["bdf"][0], exp["bdf"][1],
                 exp["bdf"][2], exp["reg"], exp["val"],
                 "yes" if ok else "no"))
        if not ok:
            print("PB004_MISMATCH expected_bdf=%02x:%02x.%x expected_reg=0x%02x got=%s"
                  % (exp["bdf"][0], exp["bdf"][1], exp["bdf"][2],
                     exp["reg"], got["line"]))
            failures += 1
    if len(trace) > len(expected):
        failures += len(trace) - len(expected)
        for extra in trace[len(expected):]:
            print("PB004_EXTRA_TRACE " + extra["line"])

    for seq, reason in absent:
        print("PB004_ABSENT seq=%s reason=%s" % (seq, reason))

    for p in ports:
        if p["seq"] in ("02", "04") and p["val"] != 0xFFFFFFFF:
            v = p["val"]
            print("PB004_PSS seq=%s raw=0x%08x primary=%02x secondary=%02x "
                  "subordinate=%02x"
                  % (p["seq"], v, v & 0xFF, (v >> 8) & 0xFF, (v >> 16) & 0xFF))

    print("PB004_SUMMARY setpci_reads=%d port_reads=%d acc_reads=%d "
          "trace_events=%d expected_trace=%d absent_port_reads=%d failures=%d"
          % (len(setpci), len(ports), len(accs), len(trace), len(expected),
             len(absent), failures))
    return 1 if failures else 0


if __name__ == "__main__":
    if len(sys.argv) != 2:
        print("usage: decode_cf8.py <run1.log>", file=sys.stderr)
        sys.exit(2)
    sys.exit(main(sys.argv[1]))
