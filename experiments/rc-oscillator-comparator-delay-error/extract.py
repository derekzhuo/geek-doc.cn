#!/usr/bin/env python3
"""Extract oscillation metrics from ngspice wrdata CSVs and fit T vs comparator delay."""
import csv
import pathlib

import numpy as np

HERE = pathlib.Path(__file__).parent
C = 1e-9
I0 = 100e-6
TC1 = -1e-3
WARMUP = 100e-6

# tag: (vdd, temp_C, nominal comparator delay s, nominal buffer delay s, mode)
JOBS = {
    "d0":   (3.3, 27, 0.0,    0.0, "sym0"),
    "d50":  (3.3, 27, 50e-9,  0.0, "sym0"),
    "d100": (3.3, 27, 100e-9, 0.0, "sym0"),
    "d200": (3.3, 27, 200e-9, 0.0, "sym0"),
    "d500": (3.3, 27, 500e-9, 0.0, "sym0"),
    "b30":  (3.3, 27, 50e-9,  30e-9, "sym30"),
    "basym": (3.3, 27, 50e-9, None, "asym"),
    "v25":  (2.5, 27, 50e-9,  0.0, "sym0"),
    "v50":  (5.0, 27, 50e-9,  0.0, "sym0"),
    "tm40": (3.3, -40, 50e-9, 0.0, "sym0"),
    "t85":  (3.3, 85, 50e-9,  0.0, "sym0"),
}


def load(tag):
    """wrdata writes time/value pairs per vector: t,cap,t,q,t,clk,t,sd,t,rd."""
    rows = []
    with open(HERE / f"{tag}.csv") as fh:
        for line in fh:
            parts = line.split()
            if len(parts) != 10:
                continue
            try:
                vals = [float(x) for x in parts]
            except ValueError:
                continue
            rows.append(vals)
    a = np.array(rows)
    return a[:, 0], a[:, 1], a[:, 3], a[:, 5], a[:, 7], a[:, 9]


def crossings(t, x, level=0.5, rising=True):
    """Linear-interpolated threshold crossing times."""
    x0 = x[:-1] - level
    x1 = x[1:] - level
    if rising:
        idx = np.where((x0 <= 0) & (x1 > 0))[0]
    else:
        idx = np.where((x0 >= 0) & (x1 < 0))[0]
    frac = -x0[idx] / (x1[idx] - x0[idx])
    return t[idx] + frac * (t[idx + 1] - t[idx])


def value_at(t, x, tc):
    return np.interp(tc, t, x)


def period_stats(tr):
    tr = tr[tr > WARMUP]
    p = np.diff(tr)
    return tr, p.mean(), p.std()


def main():
    records = []
    lines = ["RC relaxation oscillator metrics (ngspice-47, C=1nF, I=100uA, tanh comparators)",
             "tag    Tq(us)   jitter(ns)  f(kHz)  Tclk(us) duty(%) clk-q(ns)  Vp(V)  Vt(V)  Tideal(us)"]
    for tag, (vdd, temp, tpc, tbuf, mode) in JOBS.items():
        t, cap, q, clk, sd, rd = load(tag)
        qr, tq, jit = period_stats(crossings(t, q, rising=True))
        qf = crossings(t, q, rising=False)
        qf = qf[qf > WARMUP]
        cr = crossings(t, clk, level=0.5 * vdd, rising=True)
        cf = crossings(t, clk, level=0.5 * vdd, rising=False)
        cr = cr[cr > WARMUP]
        cf = cf[cf > WARMUP]
        tclk = np.diff(cr).mean()
        high = cf - cr[: len(cf)]
        # pair each rising with the next falling for duty
        high = np.array([cf[cf > r][0] - r for r in cr if np.any(cf > r)])
        duty = 100.0 * high.mean() / tclk
        phase_ns = (cr[: len(qr)] - qr[: len(cr)]).mean() * 1e9
        vp = value_at(t, cap, qf).mean()   # q falls after Vhi crossed + overshoot
        vt = value_at(t, cap, qr).mean()   # q rises after Vlo crossed - undershoot
        ieff = I0 * (1 + TC1 * (temp - 27))
        tideal = 2 * C * (0.4 * vdd) / ieff
        rec = dict(tag=tag, vdd=vdd, temp=temp, tpc_ns=tpc * 1e9, tbuf_ns=(None if tbuf is None else tbuf * 1e9),
                   mode=mode, Tq_us=tq * 1e6, jitter_ns=jit * 1e9, f_khz=1e-3 / tq,
                   Tclk_us=tclk * 1e6, duty_pct=duty, phase_ns=phase_ns,
                   Vp=vp, Vt=vt, Vhi=0.7 * vdd, Vlo=0.3 * vdd, Tideal_us=tideal * 1e6)
        records.append(rec)
        lines.append(f"{tag:6s} {tq*1e6:8.4f} {jit*1e9:10.3f} {1e-3/tq:8.3f} {tclk*1e6:9.4f} "
                     f"{duty:7.2f} {phase_ns:9.2f} {vp:7.4f} {vt:7.4f} {tideal*1e6:11.4f}")

    with open(HERE / "metrics.csv", "w", newline="") as fh:
        w = csv.DictWriter(fh, fieldnames=list(records[0].keys()))
        w.writeheader()
        w.writerows(records)

    # linear fit Tq = a + b*tpc over the comparator delay sweep
    sweep = [r for r in records if r["tag"].startswith("d")]
    x = np.array([r["tpc_ns"] for r in sweep])
    y = np.array([r["Tq_us"] for r in sweep]) * 1e3  # ns
    b, a = np.polyfit(x, y, 1)
    yhat = b * x + a
    resid = y - yhat
    lines.append("")
    lines.append("Linear fit Tq vs comparator delay (delay sweep d0..d500):")
    lines.append(f"  slope b = {b:.4f} ns/ns (analytic expectation 4.0000)")
    lines.append(f"  intercept a = {a:.2f} ns (zero-delay T0 analytic = "
                 f"{records[0]['Tideal_us']*1e3:.2f} ns)")
    for xi, yi, ri in zip(x, y, resid):
        lines.append(f"  tpc={xi:6.1f}ns  Tq={yi:9.2f}ns  fit={b*xi+a:9.2f}ns  residual={ri:6.2f}ns")
    lines.append(f"  max |residual| = {np.abs(resid).max():.2f} ns, RMS = {np.sqrt((resid**2).mean()):.2f} ns")

    # overshoot check at d500
    r500 = next(r for r in records if r["tag"] == "d500")
    ov_hi = (r500["Vp"] - r500["Vhi"]) * 1e3
    ov_lo = (r500["Vlo"] - r500["Vt"]) * 1e3
    pred_ov = I0 * 500e-9 / C * 1e3
    lines.append("")
    lines.append(f"Overshoot at tpc=500ns: measured +{ov_hi:.2f}mV / -{ov_lo:.2f}mV, "
                 f"I*tpc/C prediction {pred_ov:.2f}mV")

    (HERE / "metrics.log").write_text("\n".join(lines) + "\n")
    print("\n".join(lines))


if __name__ == "__main__":
    main()
