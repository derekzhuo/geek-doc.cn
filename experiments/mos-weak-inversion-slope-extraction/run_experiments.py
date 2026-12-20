#!/usr/bin/env python3
"""Run the Sky130 weak-inversion Vgs sweep and extract subthreshold swing S.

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
NETLIST = "weak-inversion.cir"
SWEEP = RESULTS / "vgs_sweep.dat"

K_B = 1.380649e-23
Q_E = 1.602176634e-19
TEMP_K = 300.15
S_IDEAL_MV_DEC = math.log(10.0) * K_B * TEMP_K / Q_E * 1000.0

# Fixed fit windows (Id lower, Id upper, label) chosen before seeing residuals.
WINDOWS = [
    ("A", 1e-11, 1e-9, "1e-11–1e-9 A（2 个数量级）"),
    ("B", 1e-10, 1e-8, "1e-10–1e-8 A（2 个数量级）"),
    ("C", 1e-9, 1e-7, "1e-9–1e-7 A（2 个数量级）"),
    ("D", 1e-8, 1e-6, "1e-8–1e-6 A（2 个数量级）"),
    ("E", 1e-7, 1e-5, "1e-7–1e-5 A（2 个数量级）"),
    ("F", 1e-11, 1e-6, "1e-11–1e-6 A（5 个数量级）"),
    ("G", 1e-10, 1e-5, "1e-10–1e-5 A（5 个数量级）"),
]

# One-decade sliding windows whose both ends fall inside the simulated range.
SLIDING_DECADES = [-11, -10, -9, -8, -7, -6]


def run_ngspice() -> None:
    RESULTS.mkdir(exist_ok=True)
    cmd = ["ngspice", "-b", NETLIST, "-o", "results/dc.log"]
    done = subprocess.run(cmd, cwd=ROOT, capture_output=True, text=True)
    if done.returncode != 0:
        sys.stderr.write(done.stdout + done.stderr)
        raise SystemExit(f"ngspice failed with exit code {done.returncode}")


def load_sweep() -> tuple[list[float], list[float]]:
    vgs: list[float] = []
    ids: list[float] = []
    for line in SWEEP.read_text().splitlines():
        parts = line.split()
        if len(parts) < 2:
            continue
        v = float(parts[0])
        i = -float(parts[1])
        if i <= 0:
            continue
        vgs.append(v)
        ids.append(i)
    if len(vgs) < 100:
        raise SystemExit(f"sweep too short: {len(vgs)} rows")
    return vgs, ids


def finite(x: float, nd: int = 4) -> float:
    return float(f"{x:.{nd}f}")


def fit_window(vgs: list[float], ids: list[float], lo: float, hi: float) -> dict:
    """Least-squares fit log10(Id) = slope * Vgs + intercept on Id in [lo, hi]."""
    pts = [(v, math.log10(i)) for v, i in zip(vgs, ids) if lo <= i <= hi]
    n = len(pts)
    sx = sum(p[0] for p in pts)
    sy = sum(p[1] for p in pts)
    sxx = sum(p[0] ** 2 for p in pts)
    sxy = sum(p[0] * p[1] for p in pts)
    slope = (n * sxy - sx * sy) / (n * sxx - sx * sx)
    intercept = (sy - slope * sx) / n
    residuals = [p[1] - (slope * p[0] + intercept) for p in pts]
    sse = sum(r * r for r in residuals)
    sst = sum((p[1] - sy / n) ** 2 for p in pts)
    r2 = 1.0 - sse / sst if sst > 0 else 0.0
    rmse = math.sqrt(sse / n)
    max_res = max(abs(r) for r in residuals)
    s_mv = 1000.0 / slope
    return {
        "points": n,
        "id_min_a": pts[0][1],
        "id_max_a": pts[-1][1],
        "vgs_min_v": pts[0][0],
        "vgs_max_v": pts[-1][0],
        "id_actual_min_a": min(ids[k] for k, (v, _) in enumerate(zip(vgs, ids)) if lo <= ids[k] <= hi),
        "id_actual_max_a": max(ids[k] for k, (v, _) in enumerate(zip(vgs, ids)) if lo <= ids[k] <= hi),
        "slope_dec_per_v": slope,
        "s_mv_per_dec": s_mv,
        "n_eff": s_mv / S_IDEAL_MV_DEC,
        "r2": r2,
        "rmse_dex": rmse,
        "max_abs_resid_dex": max_res,
        "max_vgs_err_mv": max_res * s_mv,
        "intercept_log10_a": intercept,
    }


def vgs_at_current(vgs: list[float], ids: list[float], target: float) -> float:
    """Log-interpolated Vgs where Id crosses target."""
    for k in range(1, len(ids)):
        if ids[k - 1] < target <= ids[k]:
            frac = (math.log10(target) - math.log10(ids[k - 1])) / (
                math.log10(ids[k]) - math.log10(ids[k - 1])
            )
            return vgs[k - 1] + frac * (vgs[k] - vgs[k - 1])
    raise ValueError(f"current {target} outside sweep range")


def id_at_vgs(vgs: list[float], ids: list[float], target_v: float) -> float:
    return ids[min(range(len(vgs)), key=lambda k: abs(vgs[k] - target_v))]


def main() -> None:
    run_ngspice()
    vgs, ids = load_sweep()
    print("Python", sys.version.split()[0])
    print(f"Fixed device: sky130_fd_pr__nfet_01v8 W=10 um L=1 um; Vds=0.1 V, Vbs=0 V, TT, 27 C")
    print(f"Ideal thermal floor at {TEMP_K:.2f} K: S_ideal = ln(10)kT/q = {S_IDEAL_MV_DEC:.2f} mV/dec")
    print(f"Sweep rows: {len(vgs)}; Vgs {vgs[0]:.3f}..{vgs[-1]:.3f} V; Id {ids[0]:.3e}..{ids[-1]:.3e} A")

    rows = []
    for name, lo, hi, label in WINDOWS:
        fit = fit_window(vgs, ids, lo, hi)
        fit.update({"window": name, "label": label, "lo_a": lo, "hi_a": hi})
        rows.append(fit)
        print(
            f"[{name}] {label}: n={fit['points']}, Vgs={fit['vgs_min_v']:.3f}..{fit['vgs_max_v']:.3f} V, "
            f"S={fit['s_mv_per_dec']:.2f} mV/dec (n_eff={fit['n_eff']:.2f}), R2={fit['r2']:.6f}, "
            f"RMSE={fit['rmse_dex']:.4f} dex, max|res|={fit['max_abs_resid_dex']:.4f} dex "
            f"(~{fit['max_vgs_err_mv']:.1f} mV)"
        )

    sliding = []
    for e in SLIDING_DECADES:
        lo, hi = 10.0**e, 10.0 ** (e + 1)
        fit = fit_window(vgs, ids, lo, hi)
        center = math.log10(math.sqrt(lo * hi))
        fit.update({"decade_center_log10_a": center, "lo_a": lo, "hi_a": hi})
        sliding.append(fit)
        print(
            f"sliding {lo:.0e}..{hi:.0e} A: S={fit['s_mv_per_dec']:.2f} mV/dec, "
            f"n_eff={fit['n_eff']:.2f}, R2={fit['r2']:.6f}"
        )

    # Constant-S extrapolation error: fit only window B, then predict outside it.
    b = next(r for r in rows if r["window"] == "B")
    slope_b = b["slope_dec_per_v"]
    intercept_b = b["intercept_log10_a"]
    extrap = []
    for target in (1e-11, 1e-5, 1e-4):
        try:
            actual = vgs_at_current(vgs, ids, target)
        except ValueError:
            continue
        pred = (math.log10(target) - intercept_b) / slope_b
        extrap.append(
            {
                "target_a": target,
                "actual_vgs_v": actual,
                "predicted_vgs_v": pred,
                "error_mv": (pred - actual) * 1000.0,
            }
        )
        print(
            f"extrapolate window B to Id={target:.0e} A: actual Vgs={actual:.4f} V, "
            f"constant-S={pred:.4f} V, error={(pred - actual) * 1000:+.1f} mV"
        )

    # Same constant-S fit predicting Id at fixed Vgs above the fit window.
    fixed_vgs = []
    for v in (0.45, 0.55, 0.6):
        actual_i = id_at_vgs(vgs, ids, v)
        pred_i = 10.0 ** (slope_b * v + intercept_b)
        fixed_vgs.append(
            {
                "vgs_v": v,
                "actual_id_a": actual_i,
                "predicted_id_a": pred_i,
                "ratio_pred_over_actual": pred_i / actual_i,
            }
        )
        print(
            f"at Vgs={v:.2f} V: actual Id={actual_i:.3e} A, constant-S B predicts {pred_i:.3e} A "
            f"({pred_i / actual_i:.2f}x)"
        )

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
            "vbs_v": 0.0,
            "model_source": "skywater-pdk 7198cf647113f56041e02abf3eb623692820c5e1, models/corners/tt.spice",
        },
        "ideal_floor_mv_per_dec": S_IDEAL_MV_DEC,
        "sweep_rows": len(vgs),
        "id_min_a": ids[0],
        "id_max_a": ids[-1],
        "windows": rows,
        "sliding_decades": sliding,
        "extrapolation_from_B": extrap,
        "fixed_vgs_prediction_from_B": fixed_vgs,
    }
    (RESULTS / "metrics.json").write_text(json.dumps(metrics, indent=2, ensure_ascii=False))

    with (RESULTS / "metrics.csv").open("w", newline="") as fh:
        writer = csv.writer(fh)
        writer.writerow(
            [
                "window",
                "label",
                "points",
                "vgs_min_v",
                "vgs_max_v",
                "id_actual_min_a",
                "id_actual_max_a",
                "s_mv_per_dec",
                "n_eff",
                "r2",
                "rmse_dex",
                "max_abs_resid_dex",
                "max_vgs_err_mv",
            ]
        )
        for r in rows:
            writer.writerow(
                [
                    r["window"],
                    r["label"],
                    r["points"],
                    f"{r['vgs_min_v']:.4f}",
                    f"{r['vgs_max_v']:.4f}",
                    f"{r['id_actual_min_a']:.4e}",
                    f"{r['id_actual_max_a']:.4e}",
                    f"{r['s_mv_per_dec']:.3f}",
                    f"{r['n_eff']:.3f}",
                    f"{r['r2']:.7f}",
                    f"{r['rmse_dex']:.5f}",
                    f"{r['max_abs_resid_dex']:.5f}",
                    f"{r['max_vgs_err_mv']:.2f}",
                ]
            )

    with (RESULTS / "sliding.csv").open("w", newline="") as fh:
        writer = csv.writer(fh)
        writer.writerow(
            [
                "lo_a",
                "hi_a",
                "decade_center_log10_a",
                "points",
                "s_mv_per_dec",
                "n_eff",
                "r2",
                "max_abs_resid_dex",
            ]
        )
        for r in sliding:
            writer.writerow(
                [
                    f"{r['lo_a']:.0e}",
                    f"{r['hi_a']:.0e}",
                    f"{r['decade_center_log10_a']:.2f}",
                    r["points"],
                    f"{r['s_mv_per_dec']:.3f}",
                    f"{r['n_eff']:.3f}",
                    f"{r['r2']:.7f}",
                    f"{r['max_abs_resid_dex']:.5f}",
                ]
            )

    print("Wrote results/metrics.csv, results/sliding.csv, results/metrics.json")


if __name__ == "__main__":
    main()
