#!/usr/bin/env python3
"""Run multi-Vsb Sky130 NMOS sweeps and extract body-effect threshold data.

Only the Python standard library is required. ngspice-42 must be on PATH
(inside the geek-eda:analog image).
"""

from __future__ import annotations

import csv
import json
import math
import subprocess
import sys
from pathlib import Path

ROOT = Path(__file__).resolve().parent
RESULTS = ROOT / "results"
TEMPLATE = ROOT / "body-effect.cir"

K_B = 1.380649e-23
Q_E = 1.602176634e-19
TEMP_K = 300.15
S_IDEAL_MV_DEC = math.log(10.0) * K_B * TEMP_K / Q_E * 1000.0

# (Vsb in volts, tag used in file names)
CASES = [
    (0.0, "vsb_0p0"),
    (0.1, "vsb_0p1"),
    (0.2, "vsb_0p2"),
    (0.4, "vsb_0p4"),
    (0.6, "vsb_0p6"),
    (0.8, "vsb_0p8"),
    (1.0, "vsb_1p0"),
]

# Constant-current criterion: 100 nA * (W/L) with W=10 um, L=1 um -> 1 uA.
VTH_TARGET_A = 1.0e-7 * (10.0 / 1.0)
VTH_TARGETS_FOR_SENSITIVITY = [1e-7, 1e-6, 1e-5]
SWING_WINDOW = (1e-11, 1e-9)


def run_case(case: dict) -> None:
    vsb = case["vsb_v"]
    tag = case["tag"]
    text = TEMPLATE.read_text()
    text = text.replace("__VSB__", f"{vsb:.1f}").replace("__TAG__", tag)
    cir = RESULTS / f"{tag}.cir"
    cir.write_text(text)
    done = subprocess.run(
        ["ngspice", "-b", str(cir.relative_to(ROOT)), "-o", str((RESULTS / f"{tag}.log").relative_to(ROOT))],
        cwd=ROOT,
        capture_output=True,
        text=True,
    )
    if done.returncode != 0:
        sys.stderr.write(done.stdout + done.stderr)
        raise SystemExit(f"ngspice failed for {tag} with exit code {done.returncode}")


def load_sweep(path: Path) -> tuple[list[float], list[float]]:
    vgs: list[float] = []
    ids: list[float] = []
    for line in path.read_text().splitlines():
        parts = line.split()
        if len(parts) < 2:
            continue
        v = float(parts[0])
        i = -float(parts[1])
        if i <= 0:
            continue
        vgs.append(v)
        ids.append(i)
    return vgs, ids


def vgs_at_current(vgs: list[float], ids: list[float], target: float) -> float:
    for k in range(1, len(ids)):
        if ids[k - 1] < target <= ids[k]:
            frac = (math.log10(target) - math.log10(ids[k - 1])) / (
                math.log10(ids[k]) - math.log10(ids[k - 1])
            )
            return vgs[k - 1] + frac * (vgs[k] - vgs[k - 1])
    raise ValueError(f"current {target:.3e} A is outside the sweep range")


def id_at_vgs(vgs: list[float], ids: list[float], target_v: float) -> float:
    return ids[min(range(len(vgs)), key=lambda k: abs(vgs[k] - target_v))]


def fit_swing(vgs: list[float], ids: list[float], lo: float, hi: float) -> dict:
    pts = [(v, math.log10(i)) for v, i in zip(vgs, ids) if lo <= i <= hi]
    n = len(pts)
    sx = sum(p[0] for p in pts)
    sy = sum(p[1] for p in pts)
    sxx = sum(p[0] ** 2 for p in pts)
    sxy = sum(p[0] * p[1] for p in pts)
    slope = (n * sxy - sx * sy) / (n * sxx - sx * sx)
    intercept = (sy - slope * sx) / n
    residuals = [p[1] - (slope * p[0] + intercept) for p in pts]
    ssr = sum(r * r for r in residuals)
    sst = sum((p[1] - sy / n) ** 2 for p in pts)
    s_mv = 1000.0 / slope
    return {
        "points": n,
        "vgs_min_v": pts[0][0],
        "vgs_max_v": pts[-1][0],
        "s_mv_per_dec": s_mv,
        "n_eff": s_mv / S_IDEAL_MV_DEC,
        "r2": 1.0 - ssr / sst if sst > 0 else 0.0,
        "max_abs_resid_dex": max(abs(r) for r in residuals),
    }


def fit_body_law(points: list[tuple[float, float]]) -> dict:
    """Fit Vth = Vth0 + gamma * (sqrt(2phiF + Vsb) - sqrt(2phiF)) over a grid of 2phiF."""
    xs = [p[0] for p in points]
    ys = [p[1] for p in points]
    best = None
    for step in range(0, 1801):  # 2phiF from 0.30 V to 1.20 V in 0.5 mV steps
        two_phi = 0.30 + step * 0.0005
        f = [math.sqrt(two_phi + v) - math.sqrt(two_phi) for v in xs]
        n = len(xs)
        sf = sum(f)
        sff = sum(x * x for x in f)
        sfy = sum(x * y for x, y in zip(f, ys))
        sy = sum(ys)
        det = n * sff - sf * sf
        if abs(det) < 1e-15:
            continue
        vth0 = (sy * sff - sfy * sf) / det
        gamma = (n * sfy - sf * sy) / det
        sse = sum((y - (vth0 + gamma * fi)) ** 2 for y, fi in zip(ys, f))
        if best is None or sse < best[0]:
            best = (sse, vth0, gamma, two_phi)
    sse, vth0, gamma, two_phi = best
    residuals = [
        y - (vth0 + gamma * (math.sqrt(two_phi + x) - math.sqrt(two_phi)))
        for x, y in points
    ]
    return {
        "vth0_v": vth0,
        "gamma_v_sqrt_v": gamma,
        "two_phi_f_v": two_phi,
        "phi_f_v": two_phi / 2.0,
        "rmse_mv": math.sqrt(sse / len(points)) * 1000.0,
        "max_abs_resid_mv": max(abs(r) for r in residuals) * 1000.0,
        "residuals_mv": [r * 1000.0 for r in residuals],
        "slope_at_zero_v_per_v": gamma / (2.0 * math.sqrt(two_phi)),
    }


def linear_slope(points: list[tuple[float, float]]) -> float:
    n = len(points)
    sx = sum(p[0] for p in points)
    sy = sum(p[1] for p in points)
    sxx = sum(p[0] ** 2 for p in points)
    sxy = sum(p[0] * p[1] for p in points)
    return (n * sxy - sx * sy) / (n * sxx - sx * sx)


def main() -> None:
    RESULTS.mkdir(exist_ok=True)
    print("Python", sys.version.split()[0])
    print("Fixed device: sky130_fd_pr__nfet_01v8 W=10 um L=1 um; Vds=0.1 V, TT, 27 C")
    print(f"Threshold criterion: Id = {VTH_TARGET_A * 1e6:.1f} uA (100 nA x W/L); swing window {SWING_WINDOW[0]:.0e}-{SWING_WINDOW[1]:.0e} A")

    cases = []
    for idx, (vsb, tag) in enumerate(CASES):
        case = {"index": idx, "vsb_v": vsb, "tag": tag}
        run_case(case)
        vgs, ids = load_sweep(RESULTS / f"{tag}.dat")
        vth = vgs_at_current(vgs, ids, VTH_TARGET_A)
        swing = fit_swing(vgs, ids, *SWING_WINDOW)
        case.update(
            {
                "vth_v": vth,
                "swing": swing,
                "id_at_vgs_0p35_a": id_at_vgs(vgs, ids, 0.35),
                "id_at_vgs_0p45_a": id_at_vgs(vgs, ids, 0.45),
                "id_at_vgs_0p60_a": id_at_vgs(vgs, ids, 0.60),
                "sweep_rows": len(vgs),
                "id_min_a": ids[0],
                "id_max_a": ids[-1],
            }
        )
        cases.append(case)
        print(
            f"Vsb={vsb:.1f} V: Vth={vth:.4f} V, S(1e-11..1e-9 A)={swing['s_mv_per_dec']:.2f} mV/dec "
            f"(n_eff={swing['n_eff']:.2f}, R2={swing['r2']:.6f})"
        )

    points = [(c["vsb_v"], c["vth_v"]) for c in cases]
    fit_all = fit_body_law(points)
    print(
        f"sqrt-law fit (0..1.0 V): Vth0={fit_all['vth0_v']:.4f} V, gamma={fit_all['gamma_v_sqrt_v']:.4f} V^0.5, "
        f"2phiF={fit_all['two_phi_f_v']:.3f} V, RMSE={fit_all['rmse_mv']:.2f} mV, "
        f"max|res|={fit_all['max_abs_resid_mv']:.2f} mV"
    )
    for c, r in zip(cases, fit_all["residuals_mv"]):
        print(f"  residual at Vsb={c['vsb_v']:.1f} V: {r:+.2f} mV")
    print(
        f"sqrt-law local slope at Vsb=0: {fit_all['slope_at_zero_v_per_v'] * 1000:.1f} mV/V"
    )

    slopes = {
        "0_to_0.2_v": linear_slope([p for p in points if p[0] <= 0.2]),
        "0_to_0.4_v": linear_slope([p for p in points if p[0] <= 0.4]),
        "0_to_1.0_v": linear_slope(points),
        "0.6_to_1.0_v": linear_slope([p for p in points if p[0] >= 0.6]),
    }
    for key, val in slopes.items():
        print(f"linear chord slope {key}: {val * 1000:.1f} mV/V")

    # Fit on Vsb <= 0.4 V only, then extrapolate to 0.6..1.0 V.
    fit_partial = fit_body_law([p for p in points if p[0] <= 0.4])
    extrap = []
    for c, measured in zip(cases, [p[1] for p in points]):
        if c["vsb_v"] <= 0.4:
            continue
        pred = fit_partial["vth0_v"] + fit_partial["gamma_v_sqrt_v"] * (
            math.sqrt(fit_partial["two_phi_f_v"] + c["vsb_v"])
            - math.sqrt(fit_partial["two_phi_f_v"])
        )
        err = (pred - measured) * 1000.0
        extrap.append({"vsb_v": c["vsb_v"], "measured_vth_v": measured, "predicted_vth_v": pred, "error_mv": err})
        print(f"partial fit (<=0.4 V) -> Vsb={c['vsb_v']:.1f} V: predicted Vth={pred:.4f} V, measured={measured:.4f} V, error={err:+.2f} mV")
    print(
        f"partial fit (0..0.4 V) params: Vth0={fit_partial['vth0_v']:.4f} V, "
        f"gamma={fit_partial['gamma_v_sqrt_v']:.4f} V^0.5, 2phiF={fit_partial['two_phi_f_v']:.3f} V, "
        f"RMSE={fit_partial['rmse_mv']:.2f} mV"
    )

    # Effective current reduction at fixed Vgs when Vsb goes 0 -> 0.8 V and 0 -> 1.0 V.
    ratios = []
    for vgs_label, key in [("Vgs=0.35 V", "id_at_vgs_0p35_a"), ("Vgs=0.45 V", "id_at_vgs_0p45_a"), ("Vgs=0.60 V", "id_at_vgs_0p60_a")]:
        c0 = cases[0]
        for idx in (5, 6):
            cx = cases[idx]
            ratio = c0[key] / cx[key]
            ratios.append(
                {
                    "vgs": vgs_label,
                    "vsb_v": cx["vsb_v"],
                    "id_at_vsb0_a": c0[key],
                    "id_at_vsb_a": cx[key],
                    "ratio_id0_over_idvsb": ratio,
                }
            )
            print(f"{vgs_label}: Id(0 V)={c0[key]:.3e} A, Id({cx['vsb_v']:.1f} V)={cx[key]:.3e} A, ratio={ratio:.1f}x")

    # Sensitivity of Vth0 and delta-Vth to the constant-current criterion.
    sensitivity = []
    raw = {}
    for _vsb, tag in CASES:
        raw[tag] = load_sweep(RESULTS / f"{tag}.dat")
    for target in VTH_TARGETS_FOR_SENSITIVITY:
        v0 = vgs_at_current(*raw["vsb_0p0"], target)
        v1 = vgs_at_current(*raw["vsb_1p0"], target)
        v08 = vgs_at_current(*raw["vsb_0p8"], target)
        sensitivity.append(
            {
                "criterion_a": target,
                "vth_vsb0_v": v0,
                "vth_vsb0p8_v": v08,
                "vth_vsb1p0_v": v1,
                "delta_vth_0_to_1p0_mv": (v1 - v0) * 1000.0,
            }
        )
        print(f"criterion {target:.0e} A: Vth(0)={v0:.4f} V, Vth(1.0)={v1:.4f} V, dVth(0->1.0)={(v1 - v0) * 1000:.1f} mV")

    metrics = {
        "python": sys.version.split()[0],
        "ngspice": "ngspice-42",
        "model": {
            "device": "sky130_fd_pr__nfet_01v8",
            "w_um": 10,
            "l_um": 1,
            "corner": "TT",
            "temp_c": 27,
            "vds_v": 0.1,
            "model_source": "skywater-pdk 7198cf647113f56041e02abf3eb623692820c5e1, models/corners/tt.spice",
        },
        "threshold_criterion_a": VTH_TARGET_A,
        "criterion_note": "constant current 100 nA x (W/L), log-interpolated on a 1 mV Vgs grid",
        "swing_window_a": list(SWING_WINDOW),
        "ideal_floor_mv_per_dec": S_IDEAL_MV_DEC,
        "cases": cases,
        "body_law_fit_all": fit_all,
        "linear_chords_v_per_v": slopes,
        "body_law_fit_partial_0to0p4": fit_partial,
        "extrapolation_from_partial_fit": extrap,
        "current_ratios": ratios,
        "criterion_sensitivity": sensitivity,
    }
    (RESULTS / "metrics.json").write_text(json.dumps(metrics, indent=2, ensure_ascii=False))

    with (RESULTS / "metrics.csv").open("w", newline="") as fh:
        writer = csv.writer(fh)
        writer.writerow(
            [
                "vsb_v",
                "vth_v",
                "s_mv_per_dec",
                "n_eff",
                "swing_r2",
                "id_at_vgs_0p35_a",
                "id_at_vgs_0p45_a",
                "id_at_vgs_0p60_a",
                "fit_residual_mv",
            ]
        )
        for c, resid in zip(cases, fit_all["residuals_mv"]):
            writer.writerow(
                [
                    f"{c['vsb_v']:.1f}",
                    f"{c['vth_v']:.4f}",
                    f"{c['swing']['s_mv_per_dec']:.3f}",
                    f"{c['swing']['n_eff']:.3f}",
                    f"{c['swing']['r2']:.6f}",
                    f"{c['id_at_vgs_0p35_a']:.4e}",
                    f"{c['id_at_vgs_0p45_a']:.4e}",
                    f"{c['id_at_vgs_0p60_a']:.4e}",
                    f"{resid:+.2f}",
                ]
            )
    print("Wrote results/metrics.csv, results/metrics.json")


if __name__ == "__main__":
    main()
