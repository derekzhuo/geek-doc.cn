#!/usr/bin/env python3
"""Extract startup metrics from every wrdata CSV in this directory.

wrdata writes one leading time column per vector, so with 7 saved vectors
each row has 14 columns:
  0 time, 1 v(vin), 3 v(vout), 5 v(vrefss), 7 v(fb), 9 v(ng),
  11 i(Vins), 13 i(Vsense)
Metrics: input-current peak, pass-current peak, output overshoot vs 3.3V,
time to 90% of target, 2%-band settling time, final Vout.
"""
import csv
import glob
import os
import re

TARGET = 3.3
BAND_LO, BAND_HI = TARGET * 0.98, TARGET * 1.02
SKIP_PREFIX = ("*", "#", "Title", "Date", "Plot", "Command",
               "Transl", "Width", "Offset", "Variables")


def load(path):
    rows = []
    with open(path) as f:
        for line in f:
            if line.startswith(SKIP_PREFIX):
                continue
            vals = line.split()
            if len(vals) == 14:
                rows.append([float(x) for x in vals])
    n = len(rows)
    cols = list(zip(*rows))
    return {
        "t": cols[0], "vin": cols[1], "vout": cols[3],
        "iin": cols[11], "ipass": cols[13], "n": n,
    }


def metrics(tag, d):
    t, vout, iin, ipass = d["t"], d["vout"], d["iin"], d["ipass"]
    iin_peak = max(iin) * 1e3
    ipass_peak = max(ipass) * 1e3
    overshoot = max(0.0, max(vout) - TARGET) * 1e3
    t90 = next((tt for tt, v in zip(t, vout) if v >= 0.9 * TARGET), None)
    outside = [tt for tt, v in zip(t, vout) if not (BAND_LO <= v <= BAND_HI)]
    settle = outside[-1] if outside and BAND_LO <= vout[-1] <= BAND_HI else None
    return {
        "tag": tag,
        "points": d["n"],
        "iin_peak_mA": round(iin_peak, 3),
        "ipass_peak_mA": round(ipass_peak, 3),
        "overshoot_mV": round(overshoot, 2),
        "t90_us": round(t90 * 1e6, 2) if t90 is not None else "",
        "settle_us": round(settle * 1e6, 2) if settle is not None else "not_settled",
        "vout_final_V": round(vout[-1], 4),
    }


def main():
    out = []
    for path in sorted(glob.glob("*.csv")):
        tag = os.path.splitext(os.path.basename(path))[0]
        if tag == "metrics":
            continue
        out.append(metrics(tag, load(path)))
    fields = ["tag", "points", "iin_peak_mA", "ipass_peak_mA",
              "overshoot_mV", "t90_us", "settle_us", "vout_final_V"]
    with open("metrics.csv", "w", newline="") as f:
        w = csv.DictWriter(f, fieldnames=fields)
        w.writeheader()
        w.writerows(out)
    with open("metrics.log", "w") as f:
        f.write("LDO startup matrix metrics (ngspice wrdata, target Vout=3.3V, "
                "2% band 3.234-3.366V)\n")
        for r in out:
            f.write(
                f"{r['tag']:<22} points={r['points']:<6} "
                f"Iin_peak={r['iin_peak_mA']:>9.3f}mA "
                f"Ipass_peak={r['ipass_peak_mA']:>9.3f}mA "
                f"overshoot={r['overshoot_mV']:>7.2f}mV "
                f"t90={str(r['t90_us']):>8}us "
                f"settle={str(r['settle_us']):>12} "
                f"Vout_final={r['vout_final_V']}V\n"
            )
    print(open("metrics.log").read())


if __name__ == "__main__":
    main()
