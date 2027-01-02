#!/usr/bin/env python3
"""Independent reference model for axi-burst-splitter (R051).

Replays the splitter contract from the TB monitor files:
  * every master AR/AW splits into serial sub-bursts limited by MAXLEN+1
    beats and the 4 KiB page boundary (AxSIZE = 4 B full width);
  * the slave-side AR/AW stream is that segment schedule in order;
  * slave R/W beats follow the deterministic data/error functions mirrored
    from the TB (rdata = beat_addr ^ 0x5A5A0000, wdata = beat_addr ^ 0x3C3C0000,
    SLVERR iff ((addr>>2)+beat) % 31 == 7);
  * the master R stream is the SR stream truncated at the first SLVERR beat
    (m_rlast on that beat, rest of the segment drained, later segments skipped);
  * the master B is one per master AW: resp = first non-OKAY segment BRESP,
    and a non-OKAY segment stops issuing later segments.

All streams are compared position-by-position.
"""
import os
import sys

HERE = os.path.dirname(os.path.abspath(__file__))
RD_TAG, WR_TAG = 0x5A5A0000, 0x3C3C0000


def parse(path, tag):
    events = []
    with open(path, encoding="utf-8") as fh:
        for line in fh:
            line = line.strip()
            if line.startswith(tag):
                ev = {}
                for tok in line.split()[1:]:
                    k, v = tok.split("=", 1)
                    ev[k] = int(v, 0)
                events.append(ev)
    return events


def split_segments(addr, total_beats, maxlen):
    """Segment schedule: list of (seg_addr, seg_beats)."""
    segs = []
    a, rem = addr, total_beats
    while rem > 0:
        page_off = a & 0xFFF
        page_beats = (0x1000 - page_off) >> 2
        n = min(rem, maxlen + 1, page_beats)
        segs.append((a, n))
        a += n * 4
        rem -= n
    return segs


def beat_err(addr, beat):
    return ((addr >> 2) + beat) % 31 == 7


def main():
    cmd = sys.argv[1] if len(sys.argv) > 1 else "check"
    maxlen = int(sys.argv[2]) if len(sys.argv) > 2 else 15
    # optional third arg: monitor directory (run.sh archives one dir per config)
    res = sys.argv[3] if len(sys.argv) > 3 else os.path.join(HERE, "results")

    mar = parse(os.path.join(res, "master_ar.txt"), "MAR")
    sar = parse(os.path.join(res, "slave_ar.txt"), "SAR")
    sr = parse(os.path.join(res, "slave_r.txt"), "SR")
    mr = parse(os.path.join(res, "master_r.txt"), "MR")
    maw = parse(os.path.join(res, "master_aw.txt"), "MAW")
    saw = parse(os.path.join(res, "slave_aw.txt"), "SAW")
    sw = parse(os.path.join(res, "slave_w.txt"), "SW")
    sb_events = parse(os.path.join(res, "slave_b.txt"), "SB")
    mb = parse(os.path.join(res, "master_b.txt"), "MB")

    if cmd == "stats":
        print(f"maxlen={maxlen} mar={len(mar)} sar={len(sar)} sr={len(sr)} mr={len(mr)} "
              f"maw={len(maw)} sw={len(sw)} sb={len(sb_events)} mb={len(mb)}")
        return

    bad = []
    checks = 0

    def cmp_stream(name, exp, act, fields):
        nonlocal checks
        n = max(len(exp), len(act))
        for i in range(n):
            e = exp[i] if i < len(exp) else None
            a = act[i] if i < len(act) else None
            if e is None or a is None:
                checks += len(fields)
                bad.append(f"{name}_count idx={i} exp={len(exp)} act={len(act)}")
                break
            for f in fields:
                checks += 1
                if e[f] != a[f]:
                    if len(bad) < 12:
                        bad.append(f"{name} idx={i} field={f} exp={e[f]} act={a[f]}")

    # ---------------- read path ----------------
    exp_sar, exp_sr, exp_mr = [], [], []
    for t in mar:
        total = t["len"] + 1
        segs = split_segments(t["addr"], total, maxlen)
        abort_k, abort_b = None, None
        for k, (sa, nb) in enumerate(segs):
            for b in range(nb):
                if beat_err(sa, b):
                    abort_k, abort_b = k, b
                    break
            if abort_k is not None:
                break
        last_k = abort_k if abort_k is not None else len(segs) - 1
        for k, (sa, nb) in enumerate(segs[:last_k + 1]):
            exp_sar.append({"addr": sa, "len": nb - 1})
            for b in range(nb):
                # slave always sends the whole sub-burst; the module drains
                # the tail after an error without forwarding it
                e_sr = {"data": (sa + b * 4) ^ RD_TAG,
                        "resp": 2 if beat_err(sa, b) else 0,
                        "last": 1 if b == nb - 1 else 0}
                exp_sr.append(e_sr)
                fwd = not (k == abort_k and b > abort_b)
                if fwd:
                    e_mr = dict(e_sr)
                    e_mr["rid"] = t["mid"]
                    # master-side RLAST marks only the end of the whole master
                    # burst (or the error beat), not the end of each sub-burst
                    e_mr["last"] = 0
                    if k == abort_k and b == abort_b:
                        e_mr["last"] = 1
                    elif abort_k is None and k == last_k and b == nb - 1:
                        e_mr["last"] = 1
                    exp_mr.append(e_mr)

    cmp_stream("sar", exp_sar, sar, ["addr", "len"])
    cmp_stream("sr", exp_sr, sr, ["data", "resp", "last"])
    cmp_stream("mr", exp_mr, mr, ["rid", "data", "resp", "last"])

    # ---------------- write path ----------------
    exp_saw, exp_sw, exp_sb, exp_mb = [], [], [], []
    for t in maw:
        total = t["len"] + 1
        segs = split_segments(t["addr"], total, maxlen)
        seg_err = [any(beat_err(sa, b) for b in range(nb)) for sa, nb in segs]
        first_err = next((k for k, e in enumerate(seg_err) if e), None)
        last_k = first_err if first_err is not None else len(segs) - 1
        for k, (sa, nb) in enumerate(segs[:last_k + 1]):
            exp_saw.append({"addr": sa, "len": nb - 1})
            for b in range(nb):
                exp_sw.append({"data": (sa + b * 4) ^ WR_TAG, "strb": 15,
                               "last": 1 if b == nb - 1 else 0})
            exp_sb.append({"resp": 2 if seg_err[k] else 0})
        exp_mb.append({"bid": t["mid"],
                       "resp": 2 if first_err is not None else 0})

    cmp_stream("saw", exp_saw, saw, ["addr", "len"])
    cmp_stream("sw", exp_sw, sw, ["data", "strb", "last"])
    cmp_stream("sb", exp_sb, sb_events, ["resp"])
    cmp_stream("mb", exp_mb, mb, ["bid", "resp"])

    fails = len(bad)
    result = "PASS" if fails == 0 else "FAIL"
    print(f"maxlen={maxlen}")
    print(f"cases={len(mar) + len(maw)} "
              f"expected_sar={len(exp_sar)} sar={len(sar)} expected_sr={len(exp_sr)} sr={len(sr)} "
              f"expected_mr={len(exp_mr)} mr={len(mr)} "
              f"expected_saw={len(exp_saw)} saw={len(saw)} sw={len(sw)} expected_sb={len(exp_sb)} sb={len(sb_events)} "
              f"expected_mb={len(exp_mb)} mb={len(mb)}")
    print(f"checks={checks} failures={fails}")
    for b in bad[:12]:
        print("  " + b)
    print(f"RESULT={result} ({checks - fails}/{checks})")
    sys.exit(0 if fails == 0 else 1)


if __name__ == "__main__":
    main()
