#!/usr/bin/env python3
"""Independent reference model for axi-id-remap-interleaving (R050).

Replays the module's contract from the TB monitor files:
  * SAR order must be MAR order remapped through the remap table;
  * every SR beat belongs to the oldest outstanding AR of the same slave ID;
  * the expected master R stream is the SR stream with rid = owner(mid),
    data/resp/last passed through unchanged -- compared beat by beat.

The DUT forwards R with zero reordering, so the expected MR stream is fully
determined by (MAR, SAR, SR); any deviation means the remap/routing contract
is broken.
"""
import json
import os
import sys

HERE = os.path.dirname(os.path.abspath(__file__))

REMAP = {
    0: {0: 3, 1: 5, 2: 1, 3: 7},   # MODE=0, distinct slave IDs
    1: {0: 2, 1: 2, 2: 5, 3: 6},   # MODE=1, mid0/mid1 collide on sid2
}
DATA_TAG = 0x5C


def parse(path, tag):
    events = []
    with open(path, encoding="utf-8") as fh:
        for line in fh:
            line = line.strip()
            if not line.startswith(tag):
                continue
            ev = {}
            for tok in line.split()[1:]:
                k, v = tok.split("=", 1)
                ev[k] = int(v, 0)
            events.append(ev)
    return events


def main():
    mode = int(sys.argv[2]) if len(sys.argv) > 2 else 0
    cmd = sys.argv[1] if len(sys.argv) > 1 else "check"
    res = os.path.join(HERE, "results")
    mar = parse(os.path.join(res, "master_ar.txt"), "MAR")
    sar = parse(os.path.join(res, "slave_ar.txt"), "SAR")
    sr = parse(os.path.join(res, "slave_r.txt"), "SR")
    mr = parse(os.path.join(res, "master_r.txt"), "MR")
    remap = REMAP[mode]

    if cmd == "stats":
        print(f"mode={mode} mar={len(mar)} sar={len(sar)} sr={len(sr)} mr={len(mr)}")
        return

    # expected MR stream (same replay as above, with addr stored on append)
    outstanding = []
    bad = []
    if len(sar) != len(mar):
        bad.append(f"sar_count sar={len(sar)} mar={len(mar)}")
    for i, (a, s) in enumerate(zip(mar, sar)):
        if remap[a["mid"]] != s["sid"] or a["addr"] != s["addr"] or a["len"] != s["len"]:
            bad.append(f"sar_mismatch idx={i} mid={a['mid']} sid={s['sid']} "
                       f"addr={a['addr']:#x}/{s['addr']:#x} len={a['len']}/{s['len']}")
        outstanding.append({"sid": s["sid"], "mid": a["mid"], "addr": s["addr"],
                            "len": s["len"], "beat": 0})
    exp = []
    for i, ev in enumerate(sr):
        sid = ev["sid"]
        pick = next((e for e in outstanding if e["sid"] == sid), None)
        if pick is None:
            bad.append(f"sr_no_owner idx={i} sid={sid}")
            continue
        want = (DATA_TAG << 24) | (sid << 21) | (pick["beat"] << 13) | (pick["addr"] & 0x1FFF)
        if ev["data"] != want:
            bad.append(f"sr_data idx={i} exp=0x{want:08x} act=0x{ev['data']:08x}")
        exp.append({"rid": pick["mid"], "data": ev["data"],
                    "resp": ev["resp"], "last": ev["last"]})
        pick["beat"] += 1
        if ev["last"]:
            if pick["beat"] != pick["len"] + 1:
                bad.append(f"sr_beatcount idx={i} beat={pick['beat']} len={pick['len']}")
            outstanding.remove(pick)

    # compare expected MR vs actual MR event by event
    n = max(len(exp), len(mr))
    checks = 0
    fails = 0
    for i in range(n):
        e = exp[i] if i < len(exp) else None
        a = mr[i] if i < len(mr) else None
        if e is None or a is None:
            fails += 1
            bad.append(f"mr_count idx={i} exp={'-' if e is None else 'x'} "
                       f"act={'-' if a is None else 'x'}")
            checks += 4
            continue
        for field in ("rid", "data", "resp", "last"):
            checks += 1
            if e[field] != a[field]:
                fails += 1
                if fails <= 10:
                    bad.append(f"mr idx={i} field={field} exp={e[field]} act={a[field]}")

    # leftovers: outstanding ARs never answered
    for ent in outstanding:
        bad.append(f"outstanding_left sid={ent['sid']} mid={ent['mid']} addr={ent['addr']:#x}")
        fails += 1

    result = "PASS" if fails == 0 else "FAIL"
    print(f"mode={mode} remap={remap}")
    print(f"cases={len(mar)} expected_events={len(exp)} actual_events={len(mr)} "
          f"checks={checks} failures={fails}")
    for b in bad[:10]:
        print("  " + b)
    print(f"RESULT={result} ({len(exp) - fails}/{len(exp)})" if fails == 0
          else f"RESULT={result} failures={fails}")
    sys.exit(0 if fails == 0 else 1)


if __name__ == "__main__":
    main()
