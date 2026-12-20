#!/usr/bin/env python3
"""Extract gm/Id and fT maps for five Sky130 NMOS channel lengths.

Only the Python standard library is required. ngspice-42 must be on PATH
(inside the geek-eda:analog image).
"""

from __future__ import annotations

import json
import math
import subprocess
import sys
from pathlib import Path

ROOT = Path(__file__).resolve().parent
RESULTS = ROOT / "results"
DC_TEMPLATE = ROOT / "idvg-sweep.cir"
CGG_TEMPLATE = ROOT / "cgg-sweep.cir"
H21_TEMPLATE = ROOT / "h21-sweep.cir"

DEVICE = "sky130_fd_pr__nfet_01v8"
MODEL_REV = "7198cf647113f56041e02abf3eb623692820c5e1"
W_UM = 10.0
VDS = 1.0
VGS_SWEEP_MAX = 1.4
VGS_SWEEP_STEP = 0.001
GRID_START = 0.01
GRID_STOP = 1.39
GRID_STEP = 0.01
GM_HALF_PTS = 10
AC_FREQ_HZ = 1.0e6
BW_GMID_MIN = 8.0
LP_FT_MIN_HZ = 3.0e9
ID_FLOOR_A = 1.0e-9

# (channel length in um, tag used in file names)
L_CASES = [
    (0.15, "l0p15"),
    (0.25, "l0p25"),
    (0.5, "l0p5"),
    (1.0, "l1"),
    (2.0, "l2"),
]


def make_grid() -> list[float]:
    count = int(round((GRID_STOP - GRID_START) / GRID_STEP)) + 1
    return [round(GRID_START + i * GRID_STEP, 2) for i in range(count)]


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


def load_dc(path: Path) -> tuple[list[float], list[float]]:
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


def ols_slope(xs: list[float], ys: list[float]) -> float:
    n = len(xs)
    mean_x = sum(xs) / n
    mean_y = sum(ys) / n
    sxx = sum((x - mean_x) ** 2 for x in xs)
    sxy = sum((x - mean_x) * (y - mean_y) for x, y in zip(xs, ys))
    return sxy / sxx


def parse_cgg(log_path: Path) -> dict[float, float]:
    values: dict[float, float] = {}
    pending: float | None = None
    for line in log_path.read_text().splitlines():
        if line.startswith("PT "):
            pending = float(line.split()[1])
        elif line.startswith("cgg = ") and pending is not None:
            values[pending] = float(line.split("=")[1])
            pending = None
    return values


def load_h21(path: Path) -> tuple[list[float], list[float]]:
    freqs: list[float] = []
    gains: list[float] = []
    for line in path.read_text().splitlines():
        parts = line.split()
        if len(parts) < 2:
            continue
        try:
            freqs.append(float(parts[0]))
            gains.append(float(parts[1]))
        except ValueError:
            continue
    return freqs, gains


def unity_crossing(freqs: list[float], gains: list[float]) -> float:
    for k in range(1, len(gains)):
        if gains[k - 1] >= 1.0 > gains[k]:
            lf1 = math.log10(freqs[k - 1])
            lf2 = math.log10(freqs[k])
            lg1 = math.log10(gains[k - 1])
            lg2 = math.log10(gains[k])
            t = lg1 / (lg1 - lg2)
            return 10.0 ** (lf1 + t * (lf2 - lf1))
    raise ValueError("h21 does not cross unity inside the AC sweep")


def main() -> None:
    RESULTS.mkdir(exist_ok=True)
    grid = make_grid()
    rows_by_l: dict[float, list[dict[str, float]]] = {}

    for l_um, ltag in L_CASES:
        run_netlist(
            DC_TEMPLATE,
            {"__L__": f"{l_um:g}", "__VDS__": f"{VDS:g}", "__TAG__": f"id_{ltag}"},
            f"dc_{ltag}",
        )
        xs, ids = load_dc(RESULTS / f"id_{ltag}.dat")
        if len(xs) != int(round(VGS_SWEEP_MAX / VGS_SWEEP_STEP)) + 1:
            raise SystemExit(f"unexpected DC sweep length for L={l_um:g}: {len(xs)}")

        blocks = []
        for v in grid:
            blocks.append(
                f"alter Vg dc = {v:.2f}\n"
                f"op\n"
                f"ac lin 1 {AC_FREQ_HZ:.0e} {AC_FREQ_HZ:.0e}\n"
                f"let cgg = -imag(i(Vg))/(2*pi*{AC_FREQ_HZ:.0e})\n"
                f'echo "PT {v:.2f}"\n'
                f"print cgg\n"
            )
        run_netlist(
            CGG_TEMPLATE,
            {"__L__": f"{l_um:g}", "__VDS__": f"{VDS:g}", "__BLOCKS__": "".join(blocks)},
            f"cgg_{ltag}",
        )
        cgg = parse_cgg(RESULTS / f"cgg_{ltag}.log")
        if len(cgg) != len(grid):
            raise SystemExit(f"parsed {len(cgg)} Cgg points for L={l_um:g}, expected {len(grid)}")

        rows: list[dict[str, float]] = []
        for v in grid:
            idx = int(round(v / VGS_SWEEP_STEP))
            lo = idx - GM_HALF_PTS
            hi = idx + GM_HALF_PTS
            gm = ols_slope(xs[lo : hi + 1], ids[lo : hi + 1])
            idd = ids[idx]
            cg = cgg[v]
            gmid = gm / idd if idd > 0 else 0.0
            ft = gm / (2.0 * math.pi * cg)
            rows.append(
                {
                    "L_um": l_um,
                    "Vgs_V": v,
                    "Id_A": idd,
                    "gm_S": gm,
                    "gm_over_id_per_V": gmid,
                    "Cgg_F": cg,
                    "fT_Hz": ft,
                }
            )
        rows_by_l[l_um] = rows

    all_rows = [row for rows in rows_by_l.values() for row in rows]
    valid_rows = [r for r in all_rows if r["Id_A"] >= ID_FLOOR_A]
    with (RESULTS / "gmid_ft.csv").open("w", encoding="utf-8") as handle:
        handle.write("L_um,Vgs_V,Id_A,gm_S,gm_over_id_per_V,Cgg_F,fT_Hz\n")
        for r in all_rows:
            handle.write(
                f"{r['L_um']:.2f},{r['Vgs_V']:.2f},{r['Id_A']:.6e},{r['gm_S']:.6e},"
                f"{r['gm_over_id_per_V']:.4f},{r['Cgg_F']:.6e},{r['fT_Hz']:.6e}\n"
            )

    peak_by_l = {l_um: max(rows, key=lambda r: r["fT_Hz"]) for l_um, rows in rows_by_l.items()}
    bw_pick = max(
        (r for r in valid_rows if r["gm_over_id_per_V"] >= BW_GMID_MIN),
        key=lambda r: r["fT_Hz"],
    )
    lp_pick = max(
        (r for r in valid_rows if r["fT_Hz"] >= LP_FT_MIN_HZ),
        key=lambda r: r["gm_over_id_per_V"],
    )

    check_specs: list[tuple[str, dict[str, float]]] = [
        ("bandwidth", bw_pick),
        ("low_power", lp_pick),
    ]
    for l_um, _ in L_CASES:
        check_specs.append((f"peak_l{l_um:g}", peak_by_l[l_um]))
    h21_rows: list[dict[str, float]] = []
    seen: set[tuple[float, float]] = set()
    for _, row in check_specs:
        key = (row["L_um"], row["Vgs_V"])
        if key in seen:
            continue
        seen.add(key)
        ltag = f"l{row['L_um']:g}".replace(".", "p")
        vtag = f"v{row['Vgs_V']:.2f}".replace(".", "p")
        tag = f"h21_{ltag}_{vtag}"
        run_netlist(
            H21_TEMPLATE,
            {
                "__L__": f"{row['L_um']:g}",
                "__VDS__": f"{VDS:g}",
                "__VGS__": f"{row['Vgs_V']:.2f}",
                "__TAG__": tag,
            },
            tag,
        )
        freqs, gains = load_h21(RESULTS / f"{tag}.dat")
        ft_h21 = unity_crossing(freqs, gains)
        h21_rows.append(
            {
                "L_um": row["L_um"],
                "Vgs_V": row["Vgs_V"],
                "fT_cgg_Hz": row["fT_Hz"],
                "fT_h21_Hz": ft_h21,
                "diff_pct": (ft_h21 - row["fT_Hz"]) / row["fT_Hz"] * 100.0,
            }
        )

    summary = {
        "device": DEVICE,
        "model_rev": MODEL_REV,
        "temperature_C": 27,
        "W_um": W_UM,
        "Vds_V": VDS,
        "grid": {
            "Vgs_start_V": GRID_START,
            "Vgs_stop_V": GRID_STOP,
            "Vgs_step_V": GRID_STEP,
            "points": len(grid),
            "gm_window_mV": GM_HALF_PTS,
        },
        "ac_frequency_Hz": AC_FREQ_HZ,
        "id_floor_for_selection_A": ID_FLOOR_A,
        "thresholds": {
            "bandwidth_gm_over_id_min_per_V": BW_GMID_MIN,
            "low_power_fT_min_Hz": LP_FT_MIN_HZ,
        },
        "peak_fT_by_L": {f"{l_um:g}": peak_by_l[l_um] for l_um, _ in L_CASES},
        "selection": {"bandwidth_first": bw_pick, "low_power_first": lp_pick},
        "h21_cross_check": h21_rows,
    }
    (RESULTS / "summary.json").write_text(json.dumps(summary, indent=2) + "\n", encoding="utf-8")

    print(f"gm/Id and fT map: Sky130 {DEVICE}, W={W_UM:g} um, TT corner, 27 C")
    print(f"DC transfer sweep: Vgs 0..{VGS_SWEEP_MAX:g} V step {VGS_SWEEP_STEP * 1000:g} mV, Vds={VDS:g} V")
    print(f"AC Cgg at {AC_FREQ_HZ / 1e6:g} MHz; grid {GRID_START:g}..{GRID_STOP:g} V "
          f"step {GRID_STEP:g} V ({len(grid)} points); gm window +/-{GM_HALF_PTS} mV")
    for l_um, _ in L_CASES:
        pk = peak_by_l[l_um]
        print(f"L={l_um:g} um: peak fT={pk['fT_Hz'] / 1e9:.2f} GHz at Vgs={pk['Vgs_V']:.2f} V, "
              f"gm/Id={pk['gm_over_id_per_V']:.2f} 1/V, Cgg={pk['Cgg_F'] * 1e15:.2f} fF")
    print(f"Selection and plot floor: Id >= {ID_FLOOR_A * 1e9:g} nA ({len(valid_rows)} of {len(all_rows)} rows)")
    print(f"Selection A (bandwidth first: gm/Id >= {BW_GMID_MIN:g} 1/V, max fT):")
    print(f"  L={bw_pick['L_um']:g} um, Vgs={bw_pick['Vgs_V']:.2f} V, fT={bw_pick['fT_Hz'] / 1e9:.2f} GHz, "
          f"gm/Id={bw_pick['gm_over_id_per_V']:.2f} 1/V")
    print(f"  Id={bw_pick['Id_A']:.3e} A, gm={bw_pick['gm_S'] * 1e3:.3f} mS, "
          f"Cgg={bw_pick['Cgg_F'] * 1e15:.2f} fF")
    print(f"Selection B (low power: fT >= {LP_FT_MIN_HZ / 1e9:g} GHz, max gm/Id):")
    print(f"  L={lp_pick['L_um']:g} um, Vgs={lp_pick['Vgs_V']:.2f} V, fT={lp_pick['fT_Hz'] / 1e9:.2f} GHz, "
          f"gm/Id={lp_pick['gm_over_id_per_V']:.2f} 1/V")
    print(f"  Id={lp_pick['Id_A']:.3e} A, gm={lp_pick['gm_S'] * 1e3:.3f} mS, "
          f"Cgg={lp_pick['Cgg_F'] * 1e15:.2f} fF")
    print(f"Direct h21 unity-current-gain cross-check ({len(h21_rows)} bias points):")
    for h in h21_rows:
        print(f"  L={h['L_um']:g} um Vgs={h['Vgs_V']:.2f} V: fT(Cgg)={h['fT_cgg_Hz'] / 1e9:.2f} GHz, "
              f"fT(h21)={h['fT_h21_Hz'] / 1e9:.2f} GHz, diff={h['diff_pct']:+.1f}%")
    print(f"Wrote results/gmid_ft.csv ({len(all_rows)} rows) and results/summary.json")


if __name__ == "__main__":
    main()
