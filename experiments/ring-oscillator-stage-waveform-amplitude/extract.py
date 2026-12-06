#!/usr/bin/env python3
"""Extract ring-oscillator metrics from ngspice wrdata files (stdlib only).

wrdata repeats the time column before every vector, so a ring-N run with
N node voltages plus i(Vdd) has 2*(N+1) columns per row:
  t, v(n1), t, v(n2), ..., t, v(nN), t, i(Vdd)
Everything is derived from threshold crossings with linear interpolation:
period from 50%-VDD rising crossings, stage delay from opposite-direction
crossings of adjacent nodes, rise/fall times from 10%-90% crossings, swing
from steady-window extrema, and the energy ledger from the mean supply
current. inv_step gives the step-input cell characterization used by the
f = 1/(2N*tpd) prediction; inv_vtc gives the single-stage DC gain.
"""
import csv
import math
import pathlib

HERE = pathlib.Path(__file__).parent
VDD = 3.3
CL = 20e-15
STAGES = (3, 5, 7)
WARMUP = 40e-9
V50 = 0.5 * VDD
V10 = 0.1 * VDD
V90 = 0.9 * VDD


def load(path, nvec):
    """Return list of time columns (identical) and one list per vector."""
    width = 2 * nvec
    rows = []
    with open(HERE / path) as fh:
        for line in fh:
            parts = line.split()
            if len(parts) != width:
                continue
            try:
                vals = [float(x) for x in parts]
            except ValueError:
                continue
            rows.append(vals)
    t = [r[0] for r in rows]
    vectors = [[r[2 * i + 1] for r in rows] for i in range(nvec)]
    return t, vectors


def crossings(t, x, level, rising, tmin=0.0):
    """Linear-interpolated threshold crossing times after tmin."""
    out = []
    for i in range(len(x) - 1):
        if t[i] < tmin:
            continue
        a, b = x[i] - level, x[i + 1] - level
        if rising and a <= 0.0 < b:
            hit = True
        elif (not rising) and a >= 0.0 > b:
            hit = True
        else:
            hit = False
        if hit and b != a:
            frac = -a / (b - a)
            out.append(t[i] + frac * (t[i + 1] - t[i]))
    return out


def mean(seq):
    return sum(seq) / len(seq) if seq else float("nan")


def stage_delay(t, va, vb):
    """Mean inverter delay: every crossing of va to the next opposite one of vb."""
    deltas = []
    for rising in (True, False):
        ca = crossings(t, va, V50, rising, WARMUP)
        cb = crossings(t, vb, V50, not rising, WARMUP)
        j = 0
        for ta in ca:
            while j < len(cb) and cb[j] <= ta:
                j += 1
            if j < len(cb):
                deltas.append(cb[j] - ta)
    return mean(deltas), len(deltas)


def edge_time(t, x, level_lo, level_hi, tmin=WARMUP):
    """Mean 10-90 rise and 90-10 fall time on one node."""
    rises = []
    for tr10 in crossings(t, x, level_lo, True, tmin):
        later = [q for q in crossings(t, x, level_hi, True, tmin) if q >= tr10]
        if later:
            rises.append(later[0] - tr10)
    falls = []
    for tf90 in crossings(t, x, level_hi, False, tmin):
        later = [q for q in crossings(t, x, level_lo, False, tmin) if q >= tf90]
        if later:
            falls.append(later[0] - tf90)
    return mean(rises), mean(falls)


def ring_metrics(n):
    t, vecs = load(f"ring{n}.csv", n + 1)
    nodes = vecs[:n]
    isup = vecs[n]

    # period from node 1 rising 50% crossings
    rising1 = crossings(t, nodes[0], V50, True, WARMUP)
    periods = [b - a for a, b in zip(rising1, rising1[1:])]
    period = mean(periods)
    freq = 1.0 / period

    # per-node swing in the steady window
    k0 = next(i for i, tt in enumerate(t) if tt >= WARMUP)
    vmax, vmin, swings = [], [], []
    for x in nodes:
        seg = x[k0:]
        hi, lo = max(seg), min(seg)
        vmax.append(hi)
        vmin.append(lo)
        swings.append(hi - lo)
    swing_mean = mean(swings)

    # per-stage delay, including the closing feedback edge nN -> n1
    delays, pairs = [], []
    for k in range(n):
        d, cnt = stage_delay(t, nodes[k], nodes[(k + 1) % n])
        delays.append(d)
        pairs.append(cnt)
    tpd = mean(delays)
    identity_err = abs(period - 2 * n * tpd) / period * 100.0

    tr, tf = edge_time(t, nodes[0], V10, V90)

    # supply current: ngspice sources report negative current while delivering
    isteady = [isup[i] for i in range(k0, len(t))]
    iavg = -mean(isteady)
    ecyc = VDD * iavg * period
    e_dyn = n * CL * VDD * swing_mean
    e_sc = ecyc - e_dyn

    # startup: first rising crossing after which n1 peaks stay above 90% of
    # the steady-state maximum (envelope reaches 90% of final amplitude)
    target = 0.9 * max(vmax)
    start_t = None
    for tr0 in crossings(t, nodes[0], V50, True, 0.0):
        idx = next((i for i, tt in enumerate(t) if tt >= tr0), None)
        if idx is None:
            break
        win = [v for tt, v in zip(t, nodes[0]) if tr0 <= tt <= tr0 + period]
        if win and max(win) >= target:
            start_t = tr0
            break
    startup_ns = start_t * 1e9 if start_t is not None else float("nan")

    return dict(
        n=n, period_ns=period * 1e9, freq_mhz=freq / 1e6,
        tpd_ns=tpd * 1e9, identity_err_pct=identity_err,
        swing_v=swing_mean, swing_pct=swing_mean / VDD * 100.0,
        vmax_v=mean(vmax), vmin_v=mean(vmin),
        tr_ns=tr * 1e9, tf_ns=tf * 1e9,
        iavg_ua=iavg * 1e6, ecyc_fj=ecyc * 1e15,
        edyn_fj=e_dyn * 1e15, esc_fj=e_sc * 1e15,
        esc_pct=(e_sc / ecyc * 100.0 if ecyc else float("nan")),
        startup_ns=startup_ns, pairs=min(pairs),
    )


def cell_fixture(path):
    """tpd (both output directions) and output edge times of one inverter fixture."""
    t, vecs = load(path, 3)
    vin, vout = vecs[0], vecs[1]
    in_rise = crossings(t, vin, V50, True, 0.0)
    in_fall = crossings(t, vin, V50, False, 0.0)
    out_fall = crossings(t, vout, V50, False, 0.0)
    out_rise = crossings(t, vout, V50, True, 0.0)
    d_fall = next((o - i for i in in_rise for o in out_fall if o >= i), float("nan"))
    d_rise = next((o - i for i in in_fall for o in out_rise if o >= i), float("nan"))
    tr, tf = edge_time(t, vout, V10, V90, tmin=0.0)
    return dict(tpd_ns=(d_fall + d_rise) / 2 * 1e9,
                tpd_fall_ns=d_fall * 1e9, tpd_rise_ns=d_rise * 1e9,
                tr_ns=tr * 1e9, tf_ns=tf * 1e9)


def vtc_gain():
    t, vecs = load("inv_vtc.csv", 2)
    vin, vout = t, vecs[1]
    best, v_at = 0.0, 0.0
    vth_switch = float("nan")
    best_gap = float("inf")
    for i in range(1, len(vin) - 1):
        dv = vin[i + 1] - vin[i - 1]
        if dv <= 0:
            continue
        slope = abs((vout[i + 1] - vout[i - 1]) / dv)
        if slope > best:
            best, v_at = slope, vin[i]
        gap = abs(vout[i] - vin[i])
        if gap < best_gap:
            best_gap, vth_switch = gap, vin[i]
    return dict(dc_gain=best, gain_at_vin=v_at, switch_v=vth_switch)


def main():
    rings = [ring_metrics(n) for n in STAGES]
    step = cell_fixture("inv_step.csv")
    slew = cell_fixture("inv_slew.csv")
    vtc = vtc_gain()

    fields = list(rings[0].keys())
    with open(HERE / "metrics.csv", "w", newline="") as fh:
        w = csv.DictWriter(fh, fieldnames=fields)
        w.writeheader()
        w.writerows(rings)

    lines = [
        "$ python3 extract.py",
        "Ring oscillator stage-count comparison (ngspice-47, level-1 teaching models,",
        "VDD=3.3V, identical Wp=4u/Wn=2u L=1u inverters, identical CL=20fF per node)",
        f"sharp-step fixture (10ps input edge): tpd={step['tpd_ns']:.4f}ns "
        f"(fall {step['tpd_fall_ns']:.4f}ns, rise {step['tpd_rise_ns']:.4f}ns), "
        f"output rise(10-90)={step['tr_ns']:.4f}ns, fall={step['tf_ns']:.4f}ns",
        f"in-ring-slew fixture (140ps input edge): tpd={slew['tpd_ns']:.4f}ns "
        f"(fall {slew['tpd_fall_ns']:.4f}ns, rise {slew['tpd_rise_ns']:.4f}ns), "
        f"output rise(10-90)={slew['tr_ns']:.4f}ns, fall={slew['tf_ns']:.4f}ns",
        f"single-inverter VTC: max DC gain |dVout/dVin|={vtc['dc_gain']:.2f} at "
        f"Vin={vtc['gain_at_vin']:.3f}V, switching threshold Vm={vtc['switch_v']:.3f}V",
        "",
        "N   f(MHz)  T(ns)  tpd(ns)  T-2Ntpd(%)  swing(V) swing(%)  Vmax(V) Vmin(V)"
        "  tr(ns) tf(ns)  Iavg(uA) Ecyc(fJ) Edyn(fJ) Esc(fJ) Esc(%) startup(ns)",
    ]
    for r in rings:
        lines.append(
            f"{r['n']}  {r['freq_mhz']:7.3f} {r['period_ns']:6.3f} {r['tpd_ns']:7.4f} "
            f"{r['identity_err_pct']:10.3f}  {r['swing_v']:7.4f} {r['swing_pct']:7.2f} "
            f"{r['vmax_v']:7.4f} {r['vmin_v']:7.4f}  {r['tr_ns']:6.3f} {r['tf_ns']:6.3f} "
            f"{r['iavg_ua']:8.3f} {r['ecyc_fj']:8.3f} {r['edyn_fj']:8.3f} "
            f"{r['esc_fj']:7.3f} {r['esc_pct']:6.2f} {r['startup_ns']:11.3f}"
        )
    lines.append("")
    lines.append("Formula check f_pred = 1/(2N*tpd), two characterization fixtures:")
    for r in rings:
        fp_step = 1.0 / (2 * r["n"] * step["tpd_ns"] * 1e-9) / 1e6
        fp_slew = 1.0 / (2 * r["n"] * slew["tpd_ns"] * 1e-9) / 1e6
        e_step = (fp_step - r["freq_mhz"]) / r["freq_mhz"] * 100.0
        e_slew = (fp_slew - r["freq_mhz"]) / r["freq_mhz"] * 100.0
        lines.append(f"  N={r['n']}: measured {r['freq_mhz']:7.3f}MHz | "
                     f"step fixture {fp_step:7.3f}MHz ({e_step:+.2f}%) | "
                     f"slew fixture {fp_slew:7.3f}MHz ({e_slew:+.2f}%)")
    lines.append("")
    lines.append("Settling estimate 1-exp(-0.69N): "
                 + ", ".join(f"N={n}: {(1 - math.exp(-0.69 * n)) * 100:.1f}%"
                             for n in STAGES))
    (HERE / "metrics.log").write_text("\n".join(lines) + "\n")
    print("\n".join(lines))


if __name__ == "__main__":
    main()
