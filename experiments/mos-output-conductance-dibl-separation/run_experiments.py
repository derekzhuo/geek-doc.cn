#!/usr/bin/env python3
"""Run output-characteristic and Vth-vs-Vds sweeps for two Sky130 NMOS lengths.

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
VT_TEMPLATE = ROOT / "vt-sweep.cir"
OUT_TEMPLATE = ROOT / "output-sweep.cir"

DEVICE = "sky130_fd_pr__nfet_01v8"
W_UM = 10.0

# (channel length in um, tag used in file names)
CASES = [
    (2.0, "l2"),
    (0.25, "l0p25"),
]

# (Vds in volts, tag) for the threshold sweeps
DIBL_CASES = [
    (0.05, "0p05"),
    (0.1, "0p1"),
    (0.2, "0p2"),
    (0.4, "0p4"),
    (0.6, "0p6"),
    (0.8, "0p8"),
    (1.0, "1p0"),
    (1.2, "1p2"),
    (1.3, "1p3"),
    (1.4, "1p4"),
    (1.5, "1p5"),
    (1.6, "1p6"),
    (1.8, "1p8"),
]

# (Vgs in volts, tag) for the output-characteristic sweeps
OUTPUT_CASES = [
    (0.8, "0p8"),
    (1.0, "1p0"),
    (1.2, "1p2"),
]

VGS_SWEEP_MAX = 1.4  # extended past 1.2 V so gm at 1.2 V uses a symmetric window
VDS_SWEEP_MAX = 1.8
BIAS_VDS = 1.4
LOCAL_WINDOW = (1.3, 1.5)
SAT_WINDOW = (1.0, 1.8)
GM_HALF_WINDOW = 0.01
CURRENT_CRITERION_PER_WL = 1.0e-7  # 100 nA x (W/L)


def vth_target_for(l_um: float) -> float:
    return CURRENT_CRITERION_PER_WL * (W_UM / l_um)


def run_netlist(template: Path, replacements: dict[str, str], tag: str) -> None:
    text = template.read_text()
    for key, val in replacements.items():
        text = text.replace(key, val)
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
    xs: list[float] = []
    ys: list[float] = []
    for line in path.read_text().splitlines():
        parts = line.split()
        if len(parts) < 2:
            continue
        try:
            x = float(parts[0])
            y = -float(parts[1])
        except ValueError:
            continue
        xs.append(x)
        ys.append(y)
    return xs, ys


def vgs_at_current(vgs: list[float], ids: list[float], target: float) -> float:
    for k in range(1, len(ids)):
        if ids[k - 1] < target <= ids[k]:
            frac = (math.log10(target) - math.log10(ids[k - 1])) / (
                math.log10(ids[k]) - math.log10(ids[k - 1])
            )
            return vgs[k - 1] + frac * (vgs[k] - vgs[k - 1])
    raise ValueError(f"current {target:.3e} A is outside the sweep range")


def nearest(xs: list[float], ys: list[float], target: float) -> float:
    k = min(range(len(xs)), key=lambda i: abs(xs[i] - target))
    return ys[k]


def linear_fit(points: list[tuple[float, float]]) -> dict:
    n = len(points)
    sx = sum(p[0] for p in points)
    sy = sum(p[1] for p in points)
    sxx = sum(p[0] ** 2 for p in points)
    sxy = sum(p[0] * p[1] for p in points)
    slope = (n * sxy - sx * sy) / (n * sxx - sx * sx)
    intercept = (sy - slope * sx) / n
    residuals = [y - (slope * x + intercept) for x, y in points]
    sse = sum(r * r for r in residuals)
    sst = sum((y - sy / n) ** 2 for y in (p[1] for p in points))
    return {
        "points": n,
        "slope": slope,
        "intercept": intercept,
        "r2": 1.0 - sse / sst if sst > 0 else 0.0,
        "rmse": math.sqrt(sse / n),
        "max_abs_resid": max(abs(r) for r in residuals),
        "x_min": points[0][0],
        "x_max": points[-1][0],
    }


def select_window(points: list[tuple[float, float]], lo: float, hi: float) -> list[tuple[float, float]]:
    return [(x, y) for x, y in points if lo - 1e-9 <= x <= hi + 1e-9]


def main() -> None:
    RESULTS.mkdir(exist_ok=True)
    print("Python", sys.version.split()[0])
    print(
        f"Device: {DEVICE}, W={W_UM:g} um, L in {', '.join(f'{l:g}' for l, _ in CASES)} um; TT, 27 C"
    )
    for l_um, _tag in CASES:
        print(f"L={l_um:g} um: threshold criterion Id = {vth_target_for(l_um) * 1e6:.2f} uA (100 nA x W/L)")
    print(
        f"Sweeps: Vgs 0..{VGS_SWEEP_MAX:g} V at {len(DIBL_CASES)} Vds points; "
        f"output Vds 0..{VDS_SWEEP_MAX:g} V at Vgs {', '.join(f'{v:.1f}' for v, _ in OUTPUT_CASES)} V"
    )

    cases_out = []
    bias_report = []
    vth_rows_csv = []
    decomp_rows_csv = []
    for l_um, l_tag in CASES:
        target = vth_target_for(l_um)
        vth_rows = []
        for vds, vtag in DIBL_CASES:
            tag = f"vt_{l_tag}_vds{vtag}"
            run_netlist(
                VT_TEMPLATE,
                {"__L__": f"{l_um:g}", "__VDS__": f"{vds:g}", "__TAG__": tag},
                tag,
            )
            vgs, ids = load_sweep(RESULTS / f"{tag}.dat")
            vth = vgs_at_current(vgs, ids, target)
            vth_rows.append(
                {
                    "vds_v": vds,
                    "vth_v": vth,
                    "sweep_rows": len(vgs),
                    "id_min_a": ids[0],
                    "id_max_a": ids[-1],
                }
            )
            vth_rows_csv.append([f"{l_um:g}", f"{vds:g}", f"{vth:.5f}"])

        pts = [(r["vds_v"], r["vth_v"]) for r in vth_rows]
        local_fit = linear_fit(select_window(pts, *LOCAL_WINDOW))
        sat_fit = linear_fit(select_window(pts, *SAT_WINDOW))
        vth_lin = pts[0][1]
        vth_sat = pts[-1][1]
        delta_vth_mv = (vth_lin - vth_sat) * 1000.0
        vds_span = pts[-1][0] - pts[0][0]
        avg_dibl = delta_vth_mv / vds_span
        dibl_local = -local_fit["slope"] * 1000.0
        dibl_sat = -sat_fit["slope"] * 1000.0

        print(
            f"L={l_um:g} um: Vth {vth_lin:.4f} V at Vds={pts[0][0]:g} V -> {vth_sat:.4f} V at Vds={pts[-1][0]:g} V"
        )
        print(f"L={l_um:g} um: dVth={delta_vth_mv:.1f} mV, avg DIBL={avg_dibl:.1f} mV/V")
        print(
            f"L={l_um:g} um: DIBL local({LOCAL_WINDOW[0]:g}-{LOCAL_WINDOW[1]:g} V)={dibl_local:.2f} mV/V, "
            f"window({SAT_WINDOW[0]:.1f}-{SAT_WINDOW[1]:g} V)={dibl_sat:.2f} mV/V"
        )
        print(
            f"L={l_um:g} um: DIBL fit R2={sat_fit['r2']:.6f}, "
            f"max|res|={sat_fit['max_abs_resid'] * 1000:.3f} mV"
        )

        vgs_axis_x, ids_bias = load_sweep(RESULTS / f"vt_{l_tag}_vds1p4.dat")

        decomp = []
        for vgs_bias, otag in OUTPUT_CASES:
            tag = f"out_{l_tag}_vgs{otag}"
            run_netlist(
                OUT_TEMPLATE,
                {"__L__": f"{l_um:g}", "__VGS__": f"{vgs_bias:g}", "__TAG__": tag},
                tag,
            )
            vd_axis, ids_out = load_sweep(RESULTS / f"{tag}.dat")
            out_pts = list(zip(vd_axis, ids_out))
            gds_local_fit = linear_fit(select_window(out_pts, *LOCAL_WINDOW))
            gds_sat_fit = linear_fit(select_window(out_pts, *SAT_WINDOW))

            gm_fit = linear_fit(select_window(list(zip(vgs_axis_x, ids_bias)), vgs_bias - GM_HALF_WINDOW, vgs_bias + GM_HALF_WINDOW))
            gm = gm_fit["slope"]
            id_bias = nearest(vgs_axis_x, ids_bias, vgs_bias)

            gds_local = gds_local_fit["slope"]
            gds_sat = gds_sat_fit["slope"]
            gm_x_dibl = gm * dibl_local * 1e-3
            fraction = gm_x_dibl / gds_local
            clm_residual = gds_local - gm_x_dibl
            ro_local = 1.0 / gds_local
            gain = gm / gds_local
            gm_x_dibl_sat = gm * dibl_sat * 1e-3
            fraction_sat = gm_x_dibl_sat / gds_sat

            row = {
                "l_um": l_um,
                "vgs_v": vgs_bias,
                "vds_v": BIAS_VDS,
                "id_a": id_bias,
                "gm_s": gm,
                "gm_window_points": gm_fit["points"],
                "gds_local_s": gds_local,
                "gds_local_r2": gds_local_fit["r2"],
                "ro_local_ohm": ro_local,
                "intrinsic_gain": gain,
                "gds_sat_window_s": gds_sat,
                "ro_sat_window_ohm": 1.0 / gds_sat,
                "dibl_local_mv_per_v": dibl_local,
                "dibl_sat_mv_per_v": dibl_sat,
                "gm_x_dibl_local_s": gm_x_dibl,
                "dibl_fraction_local": fraction,
                "clm_residual_local_s": clm_residual,
                "gm_x_dibl_sat_s": gm_x_dibl_sat,
                "dibl_fraction_sat": fraction_sat,
            }
            decomp.append(row)
            decomp_rows_csv.append(
                [
                    f"{l_um:g}",
                    f"{vgs_bias:.1f}",
                    f"{id_bias:.4e}",
                    f"{gm:.4e}",
                    f"{gds_local:.4e}",
                    f"{ro_local:.1f}",
                    f"{gain:.1f}",
                    f"{gds_sat:.4e}",
                    f"{gm_x_dibl:.4e}",
                    f"{fraction * 100:.1f}",
                    f"{clm_residual:.4e}",
                ]
            )
            bias_report.append(
                f"L={l_um:g} um Vgs={vgs_bias:.2f} V: Id={id_bias:.3e} A, gm={gm * 1e3:.3f} mS, "
                f"gds={gds_local * 1e6:.2f} uS, ro={ro_local / 1e3:.1f} kOhm"
            )
            bias_report.append(
                f"  gm/gds={gain:.1f}, gm*DIBL={gm_x_dibl * 1e6:.2f} uS ({fraction * 100:.1f}%), "
                f"CLM={clm_residual * 1e6:+.2f} uS, window share={fraction_sat * 100:.1f}%"
            )

        cases_out.append(
            {
                "l_um": l_um,
                "l_tag": l_tag,
                "criterion_a": target,
                "vth_vds": vth_rows,
                "vth_at_vds_0p05_v": vth_lin,
                "vth_at_vds_1p8_v": vth_sat,
                "delta_vth_mv": delta_vth_mv,
                "avg_dibl_mv_per_v": avg_dibl,
                "dibl_local_mv_per_v": dibl_local,
                "dibl_sat_mv_per_v": dibl_sat,
                "dibl_local_fit": local_fit,
                "dibl_sat_fit": sat_fit,
                "decomposition": decomp,
            }
        )

    print(
        f"Decomposition at Vds={BIAS_VDS:g} V (local {LOCAL_WINDOW[0]:g}-{LOCAL_WINDOW[1]:g} V; "
        f"window share from {SAT_WINDOW[0]:.1f}-{SAT_WINDOW[1]:g} V):"
    )
    for line in bias_report:
        print(line)

    metrics = {
        "python": sys.version.split()[0],
        "ngspice": "ngspice-42",
        "model": {
            "device": DEVICE,
            "w_um": W_UM,
            "l_um_list": [l for l, _ in CASES],
            "corner": "TT",
            "temp_c": 27,
            "model_source": "skywater-pdk 7198cf647113f56041e02abf3eb623692820c5e1, models/corners/tt.spice",
        },
        "threshold_criterion_note": "constant current 100 nA x (W/L), log-interpolated on a 1 mV Vgs grid",
        "sweeps": {
            "threshold_vgs_v": [0.0, VGS_SWEEP_MAX, 0.001],
            "threshold_vds_points_v": [v for v, _ in DIBL_CASES],
            "output_vds_v": [0.0, VDS_SWEEP_MAX, 0.001],
            "output_vgs_points_v": [v for v, _ in OUTPUT_CASES],
        },
        "windows": {
            "bias_vds_v": BIAS_VDS,
            "gds_local_v": list(LOCAL_WINDOW),
            "gds_sat_window_v": list(SAT_WINDOW),
            "dibl_local_v": list(LOCAL_WINDOW),
            "dibl_sat_v": list(SAT_WINDOW),
            "gm_half_window_v": GM_HALF_WINDOW,
        },
        "cases": cases_out,
    }
    (RESULTS / "metrics.json").write_text(json.dumps(metrics, indent=2, ensure_ascii=False))

    with (RESULTS / "vth_vds.csv").open("w", newline="") as fh:
        writer = csv.writer(fh)
        writer.writerow(["l_um", "vds_v", "vth_v"])
        writer.writerows(vth_rows_csv)

    with (RESULTS / "decomp.csv").open("w", newline="") as fh:
        writer = csv.writer(fh)
        writer.writerow(
            [
                "l_um",
                "vgs_v",
                "id_a",
                "gm_s",
                "gds_local_s",
                "ro_local_ohm",
                "intrinsic_gain",
                "gds_sat_window_s",
                "gm_x_dibl_s",
                "dibl_fraction_pct",
                "clm_residual_s",
            ]
        )
        writer.writerows(decomp_rows_csv)

    print("Wrote results/vth_vds.csv, results/decomp.csv, results/metrics.json")


if __name__ == "__main__":
    main()
