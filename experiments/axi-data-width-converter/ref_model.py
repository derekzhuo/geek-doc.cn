#!/usr/bin/env python3
"""Byte-level independent reference model for axi_width_converter.

gen  <up|down> : generate deterministic AXI vector file + expected slave beats
check <up|down>: compare iverilog monitor output against the byte reference
"""
import json
import os
import random
import re
import sys

MODES = {
    "up":   {"M_BYTES": 4,  "S_BYTES": 16, "seed": 20261230},
    "down": {"M_BYTES": 16, "S_BYTES": 4,  "seed": 20261231},
}


def gen_beats(rng, n, width, sparse=False):
    data, strb = [], []
    for _ in range(n):
        data.append(rng.getrandbits(8 * width))
        if sparse:
            mask = rng.getrandbits(width)
            if mask == 0:
                mask = 1 << (rng.randrange(width))
            strb.append(mask)
        else:
            strb.append((1 << width) - 1)
    return data, strb


def make_cases(mode):
    cfg = MODES[mode]
    m, s = cfg["M_BYTES"], cfg["S_BYTES"]
    rng = random.Random(cfg["seed"])
    cases = []
    # writes: (start_addr, len, sparse)
    w_specs = [
        (0x0000_1000, 3, False),
        (0x0000_1004, 7, True),
        (0x0000_100D, 5, True),
        (0x0000_0FF0, 3, False),
        (0x0000_2008, 11, True),
        (0x0000_3000, 15, True),
    ]
    for idx, (addr,length, sparse) in enumerate(w_specs):
        data, strb = gen_beats(rng, length + 1, m, sparse)
        cases.append({"op": "W", "addr": addr, "len": length, "size": m.bit_length() - 1,
                      "id": idx % 4, "data": data, "strb": strb})
    # reads: (start_addr, arlen); slave beat count derived from the byte span
    r_specs = [
        (0x0000_1000, 3),
        (0x0000_1004, 7),
        (0x0000_100D, 5),
        (0x0000_2000, 7),
        (0x0000_3000, 3),
    ]
    for idx, (addr, length) in enumerate(r_specs):
        span = (length + 1) * m
        end = addr + span - 1
        n_s = (end >> (s.bit_length() - 1)) - (addr >> (s.bit_length() - 1)) + 1
        assert n_s <= 32, n_s
        sdata, _ = gen_beats(rng, n_s, s, False)
        cases.append({"op": "R", "addr": addr, "len": length, "size": m.bit_length() - 1,
                      "id": idx % 4, "sdata": sdata})
    return cases


def bytes_of(value, width):
    return [(value >> (8 * i)) & 0xFF for i in range(width)]


def group_beat_stream(items, pop_width, ignore_below=0):
    """items = [(byte_addr, byte_val, valid)] in strictly increasing address
    order. Reproduces the byte-stream repack rule: every output beat starts at
    the first surviving byte's pop_width-aligned window, collects all
    consecutive bytes inside that window (and inside the same 4 KiB page), and
    regenerates data/strobe/last. Invalid bytes (WSTRB=0 lanes) still occupy
    their address slot and emit a beat with strobe=0 for their lane.
    Returns list of (base_addr, data_int, strb_int, last)."""
    mask = pop_width - 1
    groups = []
    i = 0
    while i < len(items):
        while i < len(items) and items[i][0] < ignore_below:
            i += 1
        if i >= len(items):
            break
        addr0 = items[i][0]
        base = addr0 & ~mask
        limit = min(base + pop_width, (addr0 & ~0xFFF) + 0x1000)
        group = []
        while i < len(items) and items[i][0] < limit:
            group.append(items[i])
            i += 1
        data, strb = 0, 0
        for addr, val, valid in group:
            lane = addr - base
            assert 0 <= lane < pop_width, (addr, base, pop_width)
            if valid:
                data |= val << (8 * lane)
                strb |= 1 << lane
        groups.append((base, data, strb, 0))
    if groups:
        groups[-1] = groups[-1][:3] + (1,)
    return groups


def expected_for(mode, cases):
    m, s = MODES[mode]["M_BYTES"], MODES[mode]["S_BYTES"]
    expected = []
    for idx, c in enumerate(cases):
        if c["op"] == "W":
            items = []
            for k, (dw, sw) in enumerate(zip(c["data"], c["strb"])):
                bs = bytes_of(dw, m)
                for j in range(m):
                    valid = 1 if (sw & (1 << j)) else 0
                    items.append((c["addr"] + k * m + j, bs[j] if valid else 0, valid))
            beats = group_beat_stream(items, s)
            log_s = s.bit_length() - 1
            span = (c["len"] + 1) * m
            s_len = ((c["addr"] + span - 1) >> log_s) - (c["addr"] >> log_s)
            saw = {"op": "SAW", "txn": idx, "addr": c["addr"] & ~(s - 1),
                   "len": s_len, "size": s.bit_length() - 1, "burst": 1}
            sw_lines = [{"op": "SW", "txn": idx, "addr": b[0], "data": b[1],
                         "strb": b[2], "last": b[3], "wid": c["id"]} for b in beats]
            expected.extend([saw] + sw_lines + [{"op": "SB", "txn": idx, "bid": c["id"], "resp": 0}])
        else:
            items = []
            for k, ds in enumerate(c["sdata"]):
                bs = bytes_of(ds, s)
                for j in range(s):
                    items.append(((c["addr"] & ~(s - 1)) + k * s + j, bs[j], 1))
            beats = group_beat_stream(items, m, ignore_below=c["addr"])
            log_s = s.bit_length() - 1
            span = (c["len"] + 1) * m
            s_len = ((c["addr"] + span - 1) >> log_s) - (c["addr"] >> log_s)
            sar = {"op": "SAR", "txn": idx, "addr": c["addr"] & ~(s - 1),
                   "len": s_len, "size": s.bit_length() - 1, "burst": 1}
            sr_lines = [{"op": "SR", "txn": idx, "addr": (c["addr"] & ~(s - 1)) + k * s,
                         "data": ds, "last": 1 if k == len(c["sdata"]) - 1 else 0}
                        for k, ds in enumerate(c["sdata"])]
            mr_lines = [{"op": "MR", "txn": idx, "addr": b[0], "data": b[1], "last": b[3], "rid": c["id"]}
                        for b in beats]
            expected.extend([sar] + sr_lines + mr_lines)
    return expected


def parse_monitor_strict(path):
    actual = []
    with open(path, "r", encoding="utf-8") as f:
        for line in f:
            line = line.strip()
            if not line:
                continue
            d = {"op": line.split()[0]}
            for k, v in re.findall(r"(\w+)=\s*([0-9a-fA-F]+)", line):
                d[k] = int(v, 16)
            actual.append(d)
    return actual


def cmd_gen(mode):
    os.makedirs("vectors", exist_ok=True)
    os.makedirs("results", exist_ok=True)
    cfg = MODES[mode]
    cases = make_cases(mode)
    with open("vectors/seq.vec", "w", encoding="utf-8") as f:
        for c in cases:
            if c["op"] == "W":
                fields = [c["data"][k] if k <= c["len"] else 0 for k in range(32)] + \
                         [c["strb"][k] if k <= c["len"] else 0 for k in range(32)]
            else:
                fields = [c["sdata"][k] if k < len(c["sdata"]) else 0 for k in range(32)] + [0] * 32
            f.write("%s %08x %d %d %d " % (c["op"], c["addr"], c["len"], c["size"], c["id"]))
            f.write(" ".join("%x" % v for v in fields) + "\n")
    exp = expected_for(mode, cases)
    with open("results/expected_%s.json" % mode, "w", encoding="utf-8") as f:
        json.dump({"mode": mode, "M_BYTES": cfg["M_BYTES"], "S_BYTES": cfg["S_BYTES"],
                   "cases": len(cases), "expected": exp}, f, indent=1)
    print("GEN mode=%s M_BYTES=%d S_BYTES=%d cases=%d expected_events=%d" %
          (mode, cfg["M_BYTES"], cfg["S_BYTES"], len(cases), len(exp)))


def cmd_check(mode):
    cfg = MODES[mode]
    with open("results/expected_%s.json" % mode, "r", encoding="utf-8") as f:
        doc = json.load(f)
    exp = doc["expected"]
    act = parse_monitor_strict("results/slave_out.txt")
    # SR beats and MR beats can interleave across the two clock domains of the
    # converter; compare each AXI channel as its own ordered sequence.
    ops = ["SAW", "SW", "SB", "SAR", "SR", "MR"]
    checks = 0
    failures = []
    summary = []
    for op in ops:
        e_list = [e for e in exp if e["op"] == op]
        a_list = [a for a in act if a["op"] == op]
        summary.append("%s=%d/%d" % (op, len(a_list), len(e_list)))
        n = max(len(e_list), len(a_list))
        for i in range(n):
            checks += 1
            e = e_list[i] if i < len(e_list) else None
            a = a_list[i] if i < len(a_list) else None
            if e is None or a is None:
                failures.append("%s[%d] count mismatch exp=%s act=%s" % (op, i, e, a))
                continue
            for k, v in e.items():
                if k == "txn":
                    continue
                if a.get(k) != v:
                    failures.append("%s[%d] field %s exp=%s act=%s" % (op, i, k, hex(v) if isinstance(v, int) else v, a.get(k)))
                    break
    lines = [
        "mode=%s M_BYTES=%d S_BYTES=%d" % (mode, cfg["M_BYTES"], cfg["S_BYTES"]),
        "cases=%d expected_events=%d actual_events=%d checks=%d failures=%d" %
        (doc["cases"], len(exp), len(act), checks, len(failures)),
        "per-channel: " + " ".join(summary),
    ]
    lines += failures[:20]
    lines.append("RESULT=%s (%d/%d)" % ("PASS" if not failures else "FAIL", checks - len(failures), checks))
    text = "\n".join(lines) + "\n"
    with open("results/check_%s.log" % mode, "w", encoding="utf-8") as f:
        f.write(text)
    print(text.strip())
    return 0 if not failures else 1


if __name__ == "__main__":
    if len(sys.argv) != 3 or sys.argv[1] not in ("gen", "check") or sys.argv[2] not in MODES:
        print("usage: ref_model.py <gen|check> <up|down>", file=sys.stderr)
        sys.exit(2)
    sys.exit(cmd_gen(sys.argv[2]) if sys.argv[1] == "gen" else cmd_check(sys.argv[2]))
