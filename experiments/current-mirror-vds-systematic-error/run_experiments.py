#!/usr/bin/env python3
"""Measure deterministic Vds-dependent error in a 1:1 Sky130 current mirror.

The experiment has three parts:
1. A matched pair at fixed Vgs, with independent Vds1/Vds2 sweeps.
2. A diode-input simple mirror and a standard self-biased cascode mirror,
   both driven by the same 50 uA reference and swept at the output.
3. Operating-point checks for vds/vdsat and least-squares Rout extraction.

Only the Python standard library is required. ngspice-42 and the fixed
Sky130 model are expected inside the geek-eda:analog image.
"""

from __future__ import annotations

import csv
import json
import math
import os
import re
import subprocess
import sys
from datetime import date
from pathlib import Path

ROOT = Path(__file__).resolve().parent
RESULTS = ROOT / "results"
DATA = RESULTS / "data"
LOGS = RESULTS / "logs"
GENERATED = RESULTS / "generated"
for directory in (RESULTS, DATA, LOGS, GENERATED):
    directory.mkdir(parents=True, exist_ok=True)

EXPECTED_COMMIT = "7198cf647113f56041e02abf3eb623692820c5e1"
PDK_ROOT = Path(os.environ.get("SKYWATER_PDK_ROOT", "/opt/skywater-pdk")).expanduser()
MODEL_ROOT = PDK_ROOT / "libraries/sky130_fd_pr/latest"
TT_MODEL = MODEL_ROOT / "models/corners/tt.spice"
LOCK_FILE = Path("/opt/eda-golden-analog.lock")

DEVICE = "sky130_fd_pr__nfet_01v8"
INTERNAL = "msky130_fd_pr__nfet_01v8"
W_UM = 10.0
L_UM = 1.0
IREF_UA = 50.0
IREF_A = IREF_UA * 1e-6
VDD = 1.8
OUT_SWEEP_STEP = 0.001
OUT_VMAX = 1.8
GRID_VDS1 = [0.4, 0.5, 0.6, 0.7, 0.8, 0.9, 1.0, 1.1, 1.2, 1.3, 1.4, 1.5, 1.6, 1.7, 1.8]
CASCODE_GRID_VD1 = [1.2, 1.4, 1.5, 1.6, 1.7, 1.8]
FIT_WINDOW = (1.3, 1.5)
WIDE_FIT_WINDOW = (1.2, 1.8)

MODEL_INCLUDE = f'.include "{TT_MODEL}"'
OPTIONS = (
    ".options scale=1e-6 reltol=1e-8 abstol=1e-15 vntol=1e-8 "
    "itl1=500 itl2=200"
)


def assert_model_lock() -> None:
    if not TT_MODEL.exists():
        raise SystemExit(f"Sky130 TT model not found: {TT_MODEL}")
    version = subprocess.run(
        ["ngspice", "--version"], capture_output=True, text=True, check=True
    ).stdout
    first = next((line.strip() for line in version.splitlines() if "ngspice-" in line), "")
    print(f"ngspice version: {first}")
    if "ngspice-42" not in version:
        raise SystemExit("This package expects ngspice-42; refusing to mix simulator versions")
    if LOCK_FILE.exists():
        lock_text = LOCK_FILE.read_text()
        (RESULTS / "model-lock.txt").write_text(lock_text)
        print("---- /opt/eda-golden-analog.lock ----")
        print(lock_text.strip())
        print("-------------------------------------")
        if EXPECTED_COMMIT not in lock_text:
            raise SystemExit(f"Expected Sky130 commit {EXPECTED_COMMIT} is absent from lock")
    else:
        print(f"WARNING: {LOCK_FILE} absent; verifying model path only")
    # The TT corner itself includes the device model files. Check the commit
    # whenever the source tree exposes a git metadata directory.
    git_dir = PDK_ROOT / ".git"
    if git_dir.exists():
        rev = subprocess.run(
            ["git", "-C", str(PDK_ROOT), "rev-parse", "HEAD"],
            capture_output=True,
            text=True,
            check=True,
        ).stdout.strip()
        print(f"skywater-pdk HEAD: {rev}")
        if rev != EXPECTED_COMMIT:
            raise SystemExit(f"Expected PDK HEAD {EXPECTED_COMMIT}, got {rev}")
    print(f"Model: {TT_MODEL}")
    print(f"Device: {DEVICE}, W={W_UM:g} um, L={L_UM:g} um, TT, 27 C")
    print(f"Iref: {IREF_UA:g} uA; VDD: {VDD:g} V; output sweep 0..{OUT_VMAX:g} V step {OUT_SWEEP_STEP:g} V")


def deck_header(title: str) -> str:
    return f"""* {title}
* Fixed Sky130 TT model; scale=1e-6 means W/L are in micrometres.
{MODEL_INCLUDE}
{OPTIONS}
.temp 27
"""


def run_ngspice(tag: str, text: str) -> str:
    cir = GENERATED / f"{tag}.cir"
    log = LOGS / f"{tag}.log"
    cir.write_text(text)
    cmd = ["ngspice", "-b", str(cir.relative_to(ROOT)), "-o", str(log.relative_to(ROOT))]
    print("+ " + " ".join(cmd), flush=True)
    proc = subprocess.run(cmd, cwd=ROOT, capture_output=True, text=True)
    log_text = log.read_text(errors="replace") if log.exists() else ""
    if proc.returncode != 0:
        if proc.stdout.strip():
            print(proc.stdout.strip())
        if proc.stderr.strip():
            print(proc.stderr.strip(), file=sys.stderr)
    fatal = re.search(r"(?im)^(?:Error:|Fatal error:|.*fatal error)", log_text)
    if proc.returncode != 0 or fatal or "ngspice-42 done" not in log_text:
        tail = "\n".join(log_text.splitlines()[-25:])
        raise RuntimeError(f"{tag}: ngspice failed rc={proc.returncode}\n{tail}")
    return log_text


def read_wrdata(tag: str, n_vectors: int) -> list[list[float]]:
    path = DATA / f"{tag}.dat"
    rows: list[list[float]] = []
    expected = 2 * n_vectors
    for line in path.read_text().splitlines():
        fields = line.split()
        if not fields:
            continue
        values = [float(field) for field in fields]
        if len(values) != expected:
            raise ValueError(f"{tag}: expected {expected} columns, got {len(values)}: {line}")
        if not all(math.isfinite(value) for value in values):
            raise ValueError(f"{tag}: non-finite data")
        rows.append(values)
    if len(rows) < 100:
        raise ValueError(f"{tag}: only {len(rows)} data rows")
    return rows


def current_sweep(tag: str) -> list[tuple[float, float]]:
    """Return (independent voltage, positive branch current in A)."""
    rows = read_wrdata(tag, 1)
    result = []
    for row in rows:
        x, signed_i = row[0], row[1]
        current = -signed_i
        if current < -1e-12:
            raise ValueError(f"{tag}: unexpected negative branch current at {x}: {current}")
        result.append((x, max(current, 0.0)))
    return result


def pair_output_sweep(tag: str) -> list[dict[str, float]]:
    """wrdata with i(Vd2), i(Vd1): x,y pairs repeated for each vector."""
    rows = read_wrdata(tag, 2)
    result = []
    for row in rows:
        vd2, i2_signed, vd2_again, i1_signed = row
        if abs(vd2 - vd2_again) > 1e-9:
            raise ValueError(f"{tag}: mismatched sweep scales")
        result.append({"vds2": vd2, "i2": -i2_signed, "i1": -i1_signed})
    return result


def output_sweep_deck_simple(tag: str, vg: float, vds1: float) -> str:
    return deck_header(f"Simple matched pair output sweep {tag}") + f"""
Vg g 0 {vg:.12g}
Vd1 d1 0 {vds1:.12g}
Vd2 d2 0 0
X1 d1 g 0 0 {DEVICE} W={W_UM:g} L={L_UM:g}
X2 d2 g 0 0 {DEVICE} W={W_UM:g} L={L_UM:g}
.control
set filetype=ascii
set numdgt=12
dc Vd2 0 {OUT_VMAX:g} {OUT_SWEEP_STEP:g}
wrdata results/data/{tag}.dat i(Vd2) i(Vd1)
quit
.endc
.end
"""


def cascode_pair_sweep_deck(tag: str, vb: float, vt: float, vd1: float) -> str:
    """Cascode branches with fixed bottom/top gate biases and independent
    total branch terminal voltages. d1/d2 are drain-to-ground voltages; the
    internal source nodes x/y settle during the DC sweep."""
    return deck_header(f"Cascode matched branch output sweep {tag}") + f"""
Vb vb 0 {vb:.12g}
Vt vt 0 {vt:.12g}
Vd1 d1 0 {vd1:.12g}
Vd2 d2 0 0
X1 x vb 0 0 {DEVICE} W={W_UM:g} L={L_UM:g}
X2 y vb 0 0 {DEVICE} W={W_UM:g} L={L_UM:g}
X3 d1 vt x 0 {DEVICE} W={W_UM:g} L={L_UM:g}
X4 d2 vt y 0 {DEVICE} W={W_UM:g} L={L_UM:g}
.control
set filetype=ascii
set numdgt=12
dc Vd2 0 {OUT_VMAX:g} {OUT_SWEEP_STEP:g}
wrdata results/data/{tag}.dat i(Vd2) i(Vd1)
quit
.endc
.end
"""


def input_sweep_deck(vg: float) -> str:
    return deck_header("Simple matched pair input Vds sweep") + f"""
Vg g 0 {vg:.12g}
Vd1 d1 0 0
Vd2 d2 0 {vg:.12g}
X1 d1 g 0 0 {DEVICE} W={W_UM:g} L={L_UM:g}
X2 d2 g 0 0 {DEVICE} W={W_UM:g} L={L_UM:g}
.control
set filetype=ascii
set numdgt=12
dc Vd1 0 {OUT_VMAX:g} {OUT_SWEEP_STEP:g}
wrdata results/data/input-vds-sweep.dat i(Vd1)
quit
.endc
.end
"""


def closed_deck(topology: str, vout: float, *, op: bool = False) -> str:
    """Diode-input simple or standard self-biased cascode, Iref=50 uA."""
    if topology == "simple":
        devices = f"""
X1 in in 0 0 {DEVICE} W={W_UM:g} L={L_UM:g}
X2 out in 0 0 {DEVICE} W={W_UM:g} L={L_UM:g}
"""
        nodes = "v(in)"
        instance_ids = ("x1", "x2")
    elif topology == "cascode":
        devices = f"""
X1 x x 0 0 {DEVICE} W={W_UM:g} L={L_UM:g}
X2 y x 0 0 {DEVICE} W={W_UM:g} L={L_UM:g}
X3 in in x 0 {DEVICE} W={W_UM:g} L={L_UM:g}
X4 out in y 0 {DEVICE} W={W_UM:g} L={L_UM:g}
"""
        nodes = "v(in) v(x) v(y)"
        instance_ids = ("x1", "x2", "x3", "x4")
    else:
        raise ValueError(topology)

    if op:
        prints = "\n".join(
            f"print @m.{inst}.{INTERNAL}[{quantity}]"
            for inst in instance_ids
            for quantity in ("vds", "vdsat", "vgs", "gds", "gm", "id")
        )
        analysis = f"""
op
print {nodes}
print i(Vout)
{prints}
"""
    else:
        analysis = f"""
dc Vout 0 {OUT_VMAX:g} {OUT_SWEEP_STEP:g}
wrdata results/data/{topology}-output-sweep.dat i(Vout) v(in)
"""

    return deck_header(f"{topology} mirror at Iref={IREF_UA:g} uA, Vout={vout:g}") + f"""
Vdd vdd 0 {VDD:g}
Iref vdd in {IREF_UA:g}u
Vout out 0 {vout:.12g}
{devices}
.control
set filetype=ascii
set numdgt=12
{analysis}
quit
.endc
.end
"""


def run_closed_output(topology: str) -> list[dict[str, float]]:
    tag = f"{topology}-output-sweep"
    log_text = run_ngspice(tag, closed_deck(topology, 0.0))
    rows = read_wrdata(tag, 2)
    result = []
    for row in rows:
        if len(row) != 4:
            raise ValueError(f"{tag}: expected four columns, got {len(row)}")
        vout, i_signed, vout_again, vin = row
        if abs(vout - vout_again) > 1e-9:
            raise ValueError(f"{tag}: mismatched sweep scales")
        iout = -i_signed
        result.append(
            {
                "vout": vout,
                "iout": iout,
                "iout_uA": iout * 1e6,
                "error_pct": (iout / IREF_A - 1.0) * 100.0,
                "vin": vin,
            }
        )
    if len(result) != int(round(OUT_VMAX / OUT_SWEEP_STEP)) + 1:
        raise ValueError(f"{topology}: unexpected sweep length {len(result)}")
    if "No. of Data Rows" not in log_text:
        raise ValueError(f"{topology}: missing data-row diagnostic")
    return result


def run_op(topology: str, vout: float) -> dict:
    tag = f"op-{topology}-{vout:.6f}".replace(".", "p").replace("-", "m")
    log_text = run_ngspice(tag, closed_deck(topology, vout, op=True))
    result: dict[str, float] = {"vout": vout}
    node_pattern = re.compile(r"^(v\([^)]+\))\s*=\s*([-+0-9.eE]+)", re.MULTILINE)
    for name, value in node_pattern.findall(log_text):
        result[name] = float(value)
    vector_pattern = re.compile(
        r"@m\.(x\d+)\." + re.escape(INTERNAL) + r"\[(vds|vdsat|vgs|gds|gm|id)\]"
        r"\s*=\s*([-+0-9.eE]+)"
    )
    for inst, quantity, value in vector_pattern.findall(log_text):
        result[f"{inst}_{quantity}"] = float(value)
    for inst in ("x1", "x2") + (("x3", "x4") if topology == "cascode" else ()):
        for quantity in ("vds", "vdsat"):
            key = f"{inst}_{quantity}"
            if key not in result:
                raise ValueError(f"{tag}: missing {key}")
    return result


def saturated(op: dict, topology: str) -> bool:
    instances = ("x1", "x2") if topology == "simple" else ("x1", "x2", "x3", "x4")
    # The diode-connected input devices are marginal by construction only in
    # the sense Vds=Vgs; their Vds-Vdsat margin is large. Check every device.
    return all(op[f"{inst}_vds"] >= op[f"{inst}_vdsat"] for inst in instances)


def find_sat_boundary(topology: str) -> tuple[float, dict]:
    coarse = [round(i * 0.05, 4) for i in range(37)]
    ops: dict[float, dict] = {}
    flags = []
    for vout in coarse:
        op = run_op(topology, vout)
        ops[vout] = op
        flags.append(saturated(op, topology))
    # Find a first index after which every coarse point is saturated.
    first = None
    for i in range(len(coarse)):
        if all(flags[i:]):
            first = i
            break
    if first is None or first == 0:
        raise RuntimeError(f"{topology}: cannot bracket saturation boundary, flags={flags}")
    lo, hi = coarse[first - 1], coarse[first]
    for _ in range(12):
        mid = round((lo + hi) / 2, 6)
        op = ops.get(mid) or run_op(topology, mid)
        ops[mid] = op
        if saturated(op, topology):
            hi = mid
        else:
            lo = mid
    boundary = round(hi, 4)
    op_at = ops[hi]
    return boundary, op_at


def linear_fit(points: list[tuple[float, float]]) -> dict:
    n = len(points)
    if n < 10:
        raise ValueError("not enough fit points")
    sx = sum(x for x, _ in points)
    sy = sum(y for _, y in points)
    sxx = sum(x * x for x, _ in points)
    sxy = sum(x * y for x, y in points)
    slope = (n * sxy - sx * sy) / (n * sxx - sx * sx)
    intercept = (sy - slope * sx) / n
    residuals = [y - (slope * x + intercept) for x, y in points]
    sse = sum(r * r for r in residuals)
    sst = sum((y - sy / n) ** 2 for y in (yy for _, yy in points))
    return {
        "points": n,
        "slope": slope,
        "intercept": intercept,
        "r2": 1.0 - sse / sst if sst > 0 else 0.0,
        "max_abs_resid_a": max(abs(r) for r in residuals),
        "x_min": points[0][0],
        "x_max": points[-1][0],
    }


def rout_from_sweep(rows: list[dict], window: tuple[float, float]) -> dict:
    points = [
        (row["vout"], row["iout"])
        for row in rows
        if window[0] - 1e-9 <= row["vout"] <= window[1] + 1e-9
    ]
    fit = linear_fit(points)
    if fit["slope"] <= 0:
        raise ValueError(f"non-positive output conductance in {window}: {fit['slope']}")
    fit["gds_s"] = fit["slope"]
    fit["rout_ohm"] = 1.0 / fit["slope"]
    fit["rout_kohm"] = fit["rout_ohm"] / 1e3
    fit["normalized_slope_pct_per_v"] = fit["slope"] / IREF_A * 100.0
    return fit


def interp_crossing(rows: list[dict], level_pct: float, start: int, direction: int) -> float | None:
    """Find e(vout)=level in the given direction, starting at index start."""
    if direction > 0:
        indices = range(start + 1, len(rows))
        for i in indices:
            e0, e1 = rows[i - 1]["error_pct"], rows[i]["error_pct"]
            if e0 < level_pct <= e1:
                f = (level_pct - e0) / (e1 - e0)
                return rows[i - 1]["vout"] + f * (rows[i]["vout"] - rows[i - 1]["vout"])
    else:
        indices = range(start - 1, -1, -1)
        for i in indices:
            e0, e1 = rows[i]["error_pct"], rows[i + 1]["error_pct"]
            # Walking downward: current row i is lower voltage.
            if e0 <= level_pct < e1:
                f = (level_pct - e0) / (e1 - e0) if e1 != e0 else 0.0
                return rows[i]["vout"] + f * (rows[i + 1]["vout"] - rows[i]["vout"])
    return None


def error_window(rows: list[dict]) -> dict:
    zero_crossings = []
    for i in range(1, len(rows)):
        e0, e1 = rows[i - 1]["error_pct"], rows[i]["error_pct"]
        if e0 < 0 <= e1 and rows[i]["iout"] > 1e-6:
            f = -e0 / (e1 - e0)
            zero_crossings.append(
                (i - 1 + f, rows[i - 1]["vout"] + f * (rows[i]["vout"] - rows[i - 1]["vout"]))
            )
    if not zero_crossings:
        raise RuntimeError("no positive zero-error crossing")
    zero_index_f, zero_v = max(zero_crossings, key=lambda item: item[1])
    zi = int(round(zero_index_f))
    lower = interp_crossing(rows, -1.0, zi, -1)
    upper = interp_crossing(rows, 1.0, zi, +1)
    return {"zero_error_vout": zero_v, "lower_minus1pct_vout": lower, "upper_plus1pct_vout": upper}


def error_at(rows: list[dict], vout: float) -> dict:
    nearest = min(rows, key=lambda row: abs(row["vout"] - vout))
    if abs(nearest["vout"] - vout) > 1e-9:
        raise ValueError(f"no sample at {vout}")
    return nearest


def write_csv(path: Path, fieldnames: list[str], rows: list[dict]) -> None:
    with path.open("w", newline="") as handle:
        writer = csv.DictWriter(handle, fieldnames=fieldnames, extrasaction="ignore")
        writer.writeheader()
        writer.writerows(rows)


def main() -> None:
    assert_model_lock()

    # First solve the diode-input simple mirror at exactly 50 uA. Its input
    # node becomes the common Vgs for the independent-Vds matched pair.
    simple_op = run_op("simple", 0.8)
    vg = simple_op["v(in)"]
    print(f"Diode-input simple mirror at Iref={IREF_UA:g} uA: Vgs=Vds1={vg:.9f} V")
    print(
        "M1: "
        f"Vds={simple_op['x1_vds']:.9f} V, Vdsat={simple_op['x1_vdsat']:.9f} V, "
        f"gds={simple_op['x1_gds']:.6e} S, gm={simple_op['x1_gm']:.6e} S"
    )
    if abs(simple_op["x1_id"] - IREF_A) / IREF_A > 1e-4:
        raise RuntimeError(f"reference branch current mismatch: {simple_op['x1_id']}")

    # Input-side Vds sweep at fixed Vgs.
    run_ngspice("input-vds-sweep", input_sweep_deck(vg))
    input_sweep = current_sweep("input-vds-sweep")
    input_fit = linear_fit(
        [(x, i) for x, i in input_sweep if 1.3 <= x <= 1.5]
    )
    print(
        f"Input branch gds at 1.3-1.5 V: {input_fit['slope'] * 1e6:.6f} uS, "
        f"ro={1 / input_fit['slope'] / 1e3:.3f} kohm"
    )

    # Independent output sweeps, one for each input Vds. Include the exact
    # diode bias point as a special case.
    grid_rows = []
    grid_summary = {}
    input_voltages = sorted(set(GRID_VDS1 + [round(vg, 6)]))
    for vds1 in input_voltages:
        tag = f"grid-vds1-{vds1:.4f}".replace(".", "p")
        run_ngspice(tag, output_sweep_deck_simple(tag, vg, vds1))
        sweep = pair_output_sweep(tag)
        i1_values = [row["i1"] for row in sweep]
        i1 = sum(i1_values) / len(i1_values)
        if max(i1_values) - min(i1_values) > 1e-10:
            raise RuntimeError(f"{tag}: input current was not constant during output sweep")
        for row in sweep:
            if row["i2"] <= 0:
                error_pct = -100.0
            else:
                error_pct = (row["i2"] / i1 - 1.0) * 100.0
            grid_rows.append(
                {
                    "vgs": vg,
                    "vds1": vds1,
                    "vds2": row["vds2"],
                    "i1_uA": i1 * 1e6,
                    "i2_uA": row["i2"] * 1e6,
                    "ratio_i2_i1": row["i2"] / i1 if i1 else None,
                    "error_pct": error_pct,
                }
            )
        grid_summary[f"{vds1:.6f}"] = {
            "i1_uA": i1 * 1e6,
            "sweep": sweep,
        }
        i2_at_1p4 = next(row["i2"] for row in sweep if abs(row["vds2"] - 1.4) < 1e-9)
        print(
            f"Vds1={vds1:.4f} V: I1={i1 * 1e6:.6f} uA; "
            f"I2(Vds2=1.4)={i2_at_1p4 * 1e6:.6f} uA"
        )

    write_csv(
        RESULTS / "error_grid.csv",
        ["vgs", "vds1", "vds2", "i1_uA", "i2_uA", "ratio_i2_i1", "error_pct"],
        grid_rows,
    )

    # Closed-diode simple and cascode output sweeps.
    output_data = {}
    metrics = {}
    for topology in ("simple", "cascode"):
        rows = run_closed_output(topology)
        output_data[topology] = rows
        write_csv(
            RESULTS / f"{topology}-output.csv",
            ["vout", "iout_uA", "error_pct", "vin"],
            rows,
        )
        rout = rout_from_sweep(rows, FIT_WINDOW)
        rout_wide = rout_from_sweep(rows, WIDE_FIT_WINDOW)
        window = error_window(rows)
        vsat, op_at_boundary = find_sat_boundary(topology)
        metrics[topology] = {
            "rout_1p3_1p5": rout,
            "rout_1p2_1p8": rout_wide,
            **window,
            "vsat_boundary_vout": vsat,
            "op_at_vsat_boundary": op_at_boundary,
            "vin_at_vout1p4": error_at(rows, 1.4)["vin"],
        }
        print(
            f"{topology}: Rout(1.3-1.5V)={rout['rout_kohm']:.3f} kohm, "
            f"R2={rout['r2']:.8f}; +/-1% window "
            f"[{window['lower_minus1pct_vout']:.4f}, "
            f"{window['upper_plus1pct_vout'] if window['upper_plus1pct_vout'] is not None else '>1.8'}] V; "
            f"zero at {window['zero_error_vout']:.4f} V; Vds=Vdsat boundary {vsat:.4f} V"
        )

    # Same independent two-branch experiment for the cascode. Gate biases are
    # frozen at the 50 uA operating point; d1/d2 are total stack voltages.
    cascode_bias = run_op("cascode", 1.4)
    cascode_vb = cascode_bias["v(x)"]
    cascode_vt = cascode_bias["v(in)"]
    print(
        f"Cascode fixed-gate grid: bottom Vg={cascode_vb:.9f} V, "
        f"top Vg={cascode_vt:.9f} V"
    )
    cascode_grid_rows = []
    cascode_vd1_values = sorted(set(CASCODE_GRID_VD1 + [round(cascode_vt, 6)]))
    for vd1 in cascode_vd1_values:
        tag = f"cascode-grid-vd1-{vd1:.4f}".replace(".", "p")
        run_ngspice(tag, cascode_pair_sweep_deck(tag, cascode_vb, cascode_vt, vd1))
        sweep = pair_output_sweep(tag)
        i1_values = [row["i1"] for row in sweep]
        i1 = sum(i1_values) / len(i1_values)
        if max(i1_values) - min(i1_values) > 1e-10:
            raise RuntimeError(f"{tag}: input current was not constant during output sweep")
        for row in sweep:
            error_pct = -100.0 if row["i2"] <= 0 else (row["i2"] / i1 - 1.0) * 100.0
            cascode_grid_rows.append(
                {
                    "vb_v": cascode_vb,
                    "vt_v": cascode_vt,
                    "vd1": vd1,
                    "vd2": row["vds2"],
                    "i1_uA": i1 * 1e6,
                    "i2_uA": row["i2"] * 1e6,
                    "ratio_i2_i1": row["i2"] / i1 if i1 else None,
                    "error_pct": error_pct,
                }
            )
        i2_at_1p6 = next(row["i2"] for row in sweep if abs(row["vds2"] - 1.6) < 1e-9)
        print(f"Cascode Vd1={vd1:.4f} V: I1={i1 * 1e6:.6f} uA; I2(Vd2=1.6)={i2_at_1p6 * 1e6:.6f} uA")

    write_csv(
        RESULTS / "cascode_error_grid.csv",
        ["vb_v", "vt_v", "vd1", "vd2", "i1_uA", "i2_uA", "ratio_i2_i1", "error_pct"],
        cascode_grid_rows,
    )

    def cascode_grid_error(vd1: float, vd2: float) -> float:
        for row in cascode_grid_rows:
            if abs(row["vd1"] - vd1) < 1e-9 and abs(row["vd2"] - vd2) < 1e-9:
                return row["error_pct"]
        raise KeyError((vd1, vd2))

    cascode_output_sensitivity = (
        cascode_grid_error(1.6, 1.7) - cascode_grid_error(1.6, 1.5)
    ) / 0.2
    cascode_input_sensitivity = (
        cascode_grid_error(1.7, 1.6) - cascode_grid_error(1.5, 1.6)
    ) / 0.2
    cascode_selected = []
    for vd2 in [1.0, 1.2, 1.4, 1.6, 1.8]:
        item = {"vd2": vd2}
        for vd1 in [1.4, 1.6, 1.8]:
            item[f"e_vd1_{vd1:.1f}_pct"] = cascode_grid_error(vd1, vd2)
        cascode_selected.append(item)
    write_csv(
        RESULTS / "cascode-selected-branch-error.csv",
        ["vd2"] + [f"e_vd1_{v:.1f}_pct" for v in [1.4, 1.6, 1.8]],
        cascode_selected,
    )
    print(
        f"Cascode secant sensitivity near Vd=1.6 V: "
        f"d(error)/dVd2={cascode_output_sensitivity:.6f} %/V, "
        f"d(error)/dVd1={cascode_input_sensitivity:.6f} %/V"
    )

    ratio_rout = (
        metrics["cascode"]["rout_1p3_1p5"]["rout_ohm"]
        / metrics["simple"]["rout_1p3_1p5"]["rout_ohm"]
    )
    metrics["rout_improvement_ratio"] = ratio_rout

    selected_vouts = [0.2, 0.4, 0.6, 0.8, 1.0, 1.1, 1.2, 1.4, 1.6, 1.8]
    selected = []
    for vout in selected_vouts:
        item = {"vout": vout}
        for topology in ("simple", "cascode"):
            row = error_at(output_data[topology], vout)
            item[f"{topology}_iout_uA"] = row["iout_uA"]
            item[f"{topology}_error_pct"] = row["error_pct"]
        selected.append(item)
    write_csv(
        RESULTS / "selected_output_errors.csv",
        ["vout", "simple_iout_uA", "simple_error_pct", "cascode_iout_uA", "cascode_error_pct"],
        selected,
    )
    print("\nVout(V) | simple Iout(uA) err(%) | cascode Iout(uA) err(%)")
    for item in selected:
        print(
            f"{item['vout']:5.2f} | {item['simple_iout_uA']:12.6f} {item['simple_error_pct']:9.4f} | "
            f"{item['cascode_iout_uA']:12.6f} {item['cascode_error_pct']:9.4f}"
        )

    # Independent-grid selected table at Vds1 values used in the article.
    article_vds1 = [0.6, 0.8, 1.0, 1.2, 1.4]
    article_vds2 = [0.4, 0.6, 0.8, 1.0, 1.2, 1.4, 1.6]
    table = []
    for vds2 in article_vds2:
        item = {"vds2": vds2}
        for vds1 in article_vds1:
            matches = [
                row for row in grid_rows
                if abs(row["vds1"] - vds1) < 1e-9 and abs(row["vds2"] - vds2) < 1e-9
            ]
            if len(matches) != 1:
                raise RuntimeError(f"missing grid point {vds1}/{vds2}")
            item[f"e_vds1_{vds1:.1f}_pct"] = matches[0]["error_pct"]
        table.append(item)
    write_csv(
        RESULTS / "selected_vds_error_matrix.csv",
        ["vds2"] + [f"e_vds1_{v:.1f}_pct" for v in article_vds1],
        table,
    )
    print("\nIndependent Vds error matrix (percent), columns = Vds1")
    print("Vds2 | " + " | ".join(f"{v:5.1f}" for v in article_vds1))
    for item in table:
        print(
            f"{item['vds2']:4.1f} | "
            + " | ".join(f"{item[f'e_vds1_{v:.1f}_pct']:6.3f}" for v in article_vds1)
        )

    # Secant sensitivities around 1.4 V, using Vds1=1.4 as the input-side
    # reference and output-side changes at fixed input current.
    def grid_error(vds1: float, vds2: float) -> float:
        for row in grid_rows:
            if abs(row["vds1"] - vds1) < 1e-9 and abs(row["vds2"] - vds2) < 1e-9:
                return row["error_pct"]
        raise KeyError((vds1, vds2))

    output_sensitivity = (grid_error(1.4, 1.5) - grid_error(1.4, 1.3)) / 0.2
    input_sensitivity = (grid_error(1.5, 1.4) - grid_error(1.3, 1.4)) / 0.2
    metrics["sensitivity_pct_per_v"] = {
        "output_vds2_at_vds1_1p4": output_sensitivity,
        "input_vds1_at_vds2_1p4": input_sensitivity,
        "input_gds_fit_1p3_1p5_uS": input_fit["slope"] * 1e6,
        "input_ro_fit_1p3_1p5_kohm": 1 / input_fit["slope"] / 1e3,
    }
    print(
        f"\nSecant sensitivity near Vds=1.4 V: "
        f"d(error)/dVds2={output_sensitivity:.4f} %/V, "
        f"d(error)/dVds1={input_sensitivity:.4f} %/V"
    )

    # Swing interval entirely above both cascode and simple accuracy/sat
    # boundaries, chosen before looking at endpoint values.
    swing = (1.2, 1.7)
    swing_metrics = {}
    for topology in ("simple", "cascode"):
        a = error_at(output_data[topology], swing[0])
        b = error_at(output_data[topology], swing[1])
        swing_metrics[topology] = {
            "vout_lo": swing[0],
            "vout_hi": swing[1],
            "iout_lo_uA": a["iout_uA"],
            "iout_hi_uA": b["iout_uA"],
            "error_lo_pct": a["error_pct"],
            "error_hi_pct": b["error_pct"],
            "delta_iout_uA": b["iout_uA"] - a["iout_uA"],
            "delta_error_pp": b["error_pct"] - a["error_pct"],
        }
        print(
            f"{topology} swing {swing[0]:.1f}->{swing[1]:.1f} V: "
            f"Iout {a['iout_uA']:.4f}->{b['iout_uA']:.4f} uA, "
            f"error {a['error_pct']:.4f}%->{b['error_pct']:.4f}%, "
            f"delta={b['iout_uA'] - a['iout_uA']:.4f} uA"
        )
    metrics["swing"] = swing_metrics
    metrics["cascode_independent_grid"] = {
        "bottom_gate_v": cascode_vb,
        "top_gate_v": cascode_vt,
        "vd1_values_v": cascode_vd1_values,
        "output_sensitivity_pct_per_v_at_vd1_1p6": cascode_output_sensitivity,
        "input_sensitivity_pct_per_v_at_vd2_1p6": cascode_input_sensitivity,
        "selected": cascode_selected,
        "voltage_definition": "vd1/vd2 are total drain-to-ground voltages of two cascode stacks, not individual device Vds",
    }

    # Integrity assertions: these check the experiment, not a desired outcome.
    equal = [
        row for row in grid_rows
        if abs(row["vds1"] - 1.4) < 1e-9 and abs(row["vds2"] - 1.4) < 1e-9
    ]
    if len(equal) != 1 or abs(equal[0]["error_pct"]) > 1e-3:
        raise AssertionError(f"equal-Vds pair does not replicate 1:1: {equal}")
    cascode_equal = [
        row for row in cascode_grid_rows
        if abs(row["vd1"] - 1.6) < 1e-9 and abs(row["vd2"] - 1.6) < 1e-9
    ]
    if len(cascode_equal) != 1 or abs(cascode_equal[0]["error_pct"]) > 1e-3:
        raise AssertionError(f"equal-Vd cascode branches do not replicate 1:1: {cascode_equal}")
    if output_sensitivity <= 0 or input_sensitivity >= 0:
        raise AssertionError("Vds1 and Vds2 error sensitivities must have opposite signs")
    if cascode_output_sensitivity <= 0 or cascode_input_sensitivity >= 0:
        raise AssertionError("cascode Vd1 and Vd2 sensitivities must have opposite signs")
    for topology in ("simple", "cascode"):
        rows = output_data[topology]
        if not (-101 <= rows[0]["error_pct"] <= -99):
            raise AssertionError(f"{topology}: Vout=0 should show triode/cutoff current collapse")
        if metrics[topology]["lower_minus1pct_vout"] is None:
            raise AssertionError(f"{topology}: missing lower -1% crossing")
        if not (0 < metrics[topology]["vsat_boundary_vout"] < 1.8):
            raise AssertionError(f"{topology}: invalid saturation boundary")
    if metrics["simple"]["upper_plus1pct_vout"] is None:
        raise AssertionError("simple mirror should cross +1% within 1.8 V at this bias")
    if ratio_rout <= 1:
        raise AssertionError("cascode did not raise extracted Rout; check testbench")
    print("ASSERT: lock/version, 1:1 equal-bias points, sweep row counts, crossings and Rout signs PASS")

    summary = {
        "date": date.today().isoformat(),
        "simulator": "ngspice-42",
        "skywater_commit": EXPECTED_COMMIT,
        "model": str(TT_MODEL),
        "device": DEVICE,
        "w_um": W_UM,
        "l_um": L_UM,
        "temperature_c": 27,
        "corner": "TT",
        "iref_uA": IREF_UA,
        "vg_after_diode_op_V": vg,
        "options": OPTIONS,
        "fit_window_V": FIT_WINDOW,
        "wide_fit_window_V": WIDE_FIT_WINDOW,
        "grid_vds1_V": input_voltages,
        "metrics": metrics,
        "swing": swing_metrics,
        "selected_outputs": selected,
        "selected_vds_matrix": table,
    }
    (RESULTS / "metrics.json").write_text(json.dumps(summary, indent=2, ensure_ascii=False) + "\n")
    print(f"Wrote {RESULTS / 'metrics.json'}")


if __name__ == "__main__":
    main()
