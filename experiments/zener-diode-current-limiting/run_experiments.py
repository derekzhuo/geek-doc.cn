#!/usr/bin/env python3
"""BZX55C5V1 zener shunt regulator: analytic window plus ngspice DC cross-check.

Only the Python standard library is required; ngspice 47 must be on PATH.
The script writes generated netlists and logs under results/ and rewrites
the CSV/JSON summaries consumed by plot_results.py and the article tables.
"""

from __future__ import annotations

import csv
import json
import subprocess
from pathlib import Path

ROOT = Path(__file__).resolve().parent
RESULTS = ROOT / "results"

# Operating range from the article
VIN_NOM = 12.0
VIN_TOL = 0.10
VIN_MIN = round(VIN_NOM * (1.0 - VIN_TOL), 1)
VIN_MAX = round(VIN_NOM * (1.0 + VIN_TOL), 1)
IL_MAX = 0.020

# Vishay BZX55C5V1, Document 85604 Rev.2.0 (07-Nov-2024)
VZ_NOM = 5.1
VZ_MIN = 4.8
VZ_MAX = 5.4
IZT = 0.005
PZ_MAX = 0.5
ZZT = 35.0

# Teaching zener model: one reverse diode. IBV=5mA and N=6, RS=4 ohm give
# Vz(5mA)=5.100V and an analytic 5 mA slope N*Vt/IBV+RS = 35.0 ohm
# (4-6 mA central difference 35.5 ohm), matching the datasheet Vz at IZT
# and the Zzt maximum at IZT. BV is shifted by +/-0.30 V to represent the
# 4.8/5.4 V Vz tolerance at 5 mA.
BV_NOM = 5.08
BV_SHIFT = 0.30
UNITS = [
    ("low", round(BV_NOM - BV_SHIFT, 2)),
    ("nom", BV_NOM),
    ("high", round(BV_NOM + BV_SHIFT, 2)),
]
MODEL_ARGS = "IBV=5m N=6 RS=4 IS=1e-12"
SOLVER_OPTIONS = ".options reltol=1e-6 abstol=1e-14 vntol=1e-9"

RS_PICK = 150.0
RS_TOL = 0.05
RS_VALUES = [round(RS_PICK * (1.0 - RS_TOL), 1), RS_PICK, round(RS_PICK * (1.0 + RS_TOL), 1)]


def run_ngspice(name: str, netlist: str) -> str:
    cir = RESULTS / f"{name}.cir"
    cir.write_text(netlist, encoding="utf-8")
    proc = subprocess.run(["ngspice", "-b", str(cir)], capture_output=True, text=True)
    out = proc.stdout + proc.stderr
    (RESULTS / f"{name}.log").write_text(out, encoding="utf-8")
    if proc.returncode != 0:
        raise RuntimeError(f"ngspice failed for {name}:\n{out[-600:]}")
    return out


def data_rows(output: str) -> list[list[str]]:
    rows = []
    for line in output.splitlines():
        if line.startswith("DATA "):
            rows.append(line.split()[1:])
    return rows


def analytic_window(vz: float) -> tuple[float, float]:
    iz_max = PZ_MAX / vz
    rs_lower = (VIN_MAX - vz) / iz_max
    rs_upper = (VIN_MIN - vz) / (IZT + IL_MAX)
    return rs_lower, rs_upper


def write_csv(path: Path, header: list[str], rows: list[list[object]]) -> None:
    with path.open("w", newline="", encoding="utf-8") as handle:
        writer = csv.writer(handle)
        writer.writerow(header)
        writer.writerows(rows)


def simulate_iv() -> list[dict[str, float | str]]:
    """Reverse-current sweep 1-100 mA for the three Vz units."""
    netlist = f"""\
* BZX55C5V1 teaching model: reverse current sweep for three Vz units
{SOLVER_OPTIONS}
.param BVVAL={BV_NOM}
IZ 0 k DC 0
DZ 0 k DZ
.model DZ D(BV={{BVVAL}} {MODEL_ARGS})
.control
set noaskquit
foreach bv 4.78 5.08 5.38
  alterparam BVVAL=$bv
  reset
  let i = 1
  while i le 100
    alter IZ = $&i * 0.001
    op
    echo "DATA $bv $&i $&v(k) $&@dz[id]"
    let i = i + 1
  end
end
quit
.endc
.end
"""
    out = run_ngspice("zener_iv", netlist)
    rows = data_rows(out)
    table = []
    for row in rows:
        bv, iz_ma, vz, idz = map(float, row)
        unit = next(name for name, val in UNITS if abs(val - bv) < 1e-6)
        table.append(
            {
                "unit": unit,
                "bv": bv,
                "iz_mA": iz_ma,
                "vz_V": vz,
                "diode_current_mA": -idz * 1000.0,
            }
        )
    write_csv(
        RESULTS / "zener_iv.csv",
        ["unit", "bv_V", "iz_mA", "vz_V", "diode_current_mA"],
        [[r["unit"], f"{r['bv']:.2f}", f"{r['iz_mA']:.0f}", f"{r['vz_V']:.4f}", f"{r['diode_current_mA']:.4f}"] for r in table],
    )
    return table


def simulate_workpoints() -> list[dict[str, float | str | bool]]:
    """3 Vz units x 3 resistor values (150 ohm +/-5%) x 2 loads x 3 inputs."""
    netlist = f"""\
* BZX55C5V1 shunt regulator: work points across Vz units and resistor tolerance
{SOLVER_OPTIONS}
.param BVVAL={BV_NOM}
VIN in 0 DC 12
RS in vz 150
DZ 0 vz DZ
IL vz 0 DC 0
.model DZ D(BV={{BVVAL}} {MODEL_ARGS})
.control
set noaskquit
foreach bv 4.78 5.08 5.38
  alterparam BVVAL=$bv
  reset
  foreach rs 142.5 150 157.5
    alter RS = $rs
    foreach il 0 0.020
      alter IL = $il
      foreach vin 10.8 12.0 13.2
        alter VIN = $vin
        op
        echo "DATA $bv $rs $il $vin $&v(vz) $&@dz[id]"
      end
    end
  end
end
quit
.endc
.end
"""
    out = run_ngspice("workpoints", netlist)
    rows = data_rows(out)
    table = []
    for row in rows:
        bv, rs, il, vin, vz, idz = map(float, row)
        unit = next(name for name, val in UNITS if abs(val - bv) < 1e-6)
        ir = (vin - vz) / rs
        iz = ir - il
        pz = vz * iz
        pr = (vin - vz) * ir
        diode_iz = -idz
        regulated = (iz >= IZT) and (pz <= PZ_MAX)
        table.append(
            {
                "unit": unit,
                "bv": bv,
                "rs_Ohm": round(rs, 1),
                "il_mA": round(il * 1000.0, 1),
                "vin_V": round(vin, 1),
                "vz_V": vz,
                "ir_mA": ir * 1000.0,
                "iz_mA": iz * 1000.0,
                "diode_iz_mA": diode_iz * 1000.0,
                "pz_mW": pz * 1000.0,
                "pr_mW": pr * 1000.0,
                "regulated": regulated,
            }
        )
    write_csv(
        RESULTS / "workpoints.csv",
        ["unit", "bv_V", "rs_Ohm", "il_mA", "vin_V", "vz_V", "ir_mA", "iz_mA", "diode_iz_mA", "pz_mW", "pr_mW", "regulated"],
        [
            [
                r["unit"], f"{r['bv']:.2f}", f"{r['rs_Ohm']:.1f}", f"{r['il_mA']:.0f}", f"{r['vin_V']:.1f}",
                f"{r['vz_V']:.4f}", f"{r['ir_mA']:.2f}", f"{r['iz_mA']:.2f}", f"{r['diode_iz_mA']:.2f}",
                f"{r['pz_mW']:.1f}", f"{r['pr_mW']:.1f}", int(r["regulated"]),
            ]
            for r in table
        ],
    )
    return table


def simulate_rs_sweep() -> list[dict[str, float | str]]:
    """Rs 60-300 ohm at the two limiting corners for each Vz unit."""
    netlist = f"""\
* BZX55C5V1 shunt regulator: Rs sweep at limiting corners, three Vz units
{SOLVER_OPTIONS}
.param BVVAL={BV_NOM}
VIN in 0 DC 10.8
RS in vz 150
DZ 0 vz DZ
IL vz 0 DC 0.020
.model DZ D(BV={{BVVAL}} {MODEL_ARGS})
.control
set noaskquit
foreach bv 4.78 5.08 5.38
  alterparam BVVAL=$bv
  reset
  alter VIN = 10.8
  alter IL = 0.020
  let r = 60
  while r le 300
    alter RS = $&r
    op
    echo "DATA reg $bv $&r $&v(vz) $&@dz[id]"
    let r = r + 1
  end
  alter VIN = 13.2
  alter IL = 0
  let r = 60
  while r le 300
    alter RS = $&r
    op
    echo "DATA pwr $bv $&r $&v(vz) $&@dz[id]"
    let r = r + 1
  end
end
quit
.endc
.end
"""
    out = run_ngspice("rs_sweep", netlist)
    rows = data_rows(out)
    table = []
    for row in rows:
        corner_name = row[0]
        bv, rs, vz, idz = map(float, row[1:])
        corner = "reg" if corner_name == "reg" else "pwr"
        unit = next(name for name, val in UNITS if abs(val - bv) < 1e-6)
        vin = VIN_MIN if corner == "reg" else VIN_MAX
        il = IL_MAX if corner == "reg" else 0.0
        ir = (vin - vz) / rs
        iz = ir - il
        table.append(
            {
                "corner": corner,
                "unit": unit,
                "bv": bv,
                "rs_Ohm": rs,
                "vz_V": vz,
                "ir_mA": ir * 1000.0,
                "iz_mA": iz * 1000.0,
                "diode_iz_mA": -idz * 1000.0,
                "pz_mW": vz * iz * 1000.0,
                "pr_mW": (vin - vz) * ir * 1000.0,
            }
        )
    write_csv(
        RESULTS / "rs_sweep.csv",
        ["corner", "unit", "bv_V", "rs_Ohm", "vz_V", "ir_mA", "iz_mA", "pz_mW", "pr_mW"],
        [
            [
                r["corner"], r["unit"], f"{r['bv']:.2f}", f"{r['rs_Ohm']:.0f}", f"{r['vz_V']:.4f}",
                f"{r['ir_mA']:.2f}", f"{r['iz_mA']:.2f}", f"{r['pz_mW']:.1f}", f"{r['pr_mW']:.1f}",
            ]
            for r in table
        ],
    )
    return table


def simulate_corner_tables() -> None:
    """Standard ngspice DC sweep tables for Vz vs Vin at 20 mA load and open load."""
    for tag, il in (("load", "0.020"), ("open", "0")):
        label = "20 mA load" if tag == "load" else "open load"
        netlist = f"""\
* BZX55C5V1 nominal unit, Rs=150, {label}: Vz vs Vin
{SOLVER_OPTIONS}
VIN in 0 DC 0
RS in vz 150
DZ 0 vz DZ
IL vz 0 DC {il}
.model DZ D(BV={BV_NOM} {MODEL_ARGS})
.dc VIN 10.8 13.2 1.2
.print dc v(vz)
.end
"""
        run_ngspice(f"corner_table_{tag}", netlist)


def simulate_regulation() -> tuple[list[dict[str, float]], list[dict[str, float]]]:
    """Load and line regulation curves at Rs=150, nominal Vz unit."""
    load_netlist = f"""\
* BZX55C5V1 shunt regulator: load regulation at Rs=150 (nominal Vz)
{SOLVER_OPTIONS}
.param BVVAL={BV_NOM}
VIN in 0 DC 12
RS in vz 150
DZ 0 vz DZ
IL vz 0 DC 0
.model DZ D(BV={{BVVAL}} {MODEL_ARGS})
.control
set noaskquit
let iv = 0
while iv le 2
  let vinv = 10.8 + iv * 1.2
  alter VIN = $&vinv
  let il = 0
  while il le 20
    alter IL = $&il * 0.001
    op
    echo "DATA load $&vinv $&il $&v(vz) $&@dz[id]"
    let il = il + 0.5
  end
  let iv = iv + 1
end
quit
.endc
.end
"""
    line_netlist = f"""\
* BZX55C5V1 shunt regulator: line regulation at Rs=150 (nominal Vz)
{SOLVER_OPTIONS}
.param BVVAL={BV_NOM}
VIN in 0 DC 12
RS in vz 150
DZ 0 vz DZ
IL vz 0 DC 0
.model DZ D(BV={{BVVAL}} {MODEL_ARGS})
.control
set noaskquit
let lv = 0
while lv le 20
  alter IL = $&lv * 0.001
  let vv = 10.8
  while vv le 13.21
    alter VIN = $&vv
    op
    echo "DATA line $&lv $&vv $&v(vz) $&@dz[id]"
    let vv = vv + 0.05
  end
  let lv = lv + 20
end
quit
.endc
.end
"""
    out_load = run_ngspice("regulation_load", load_netlist)
    out_line = run_ngspice("regulation_line", line_netlist)
    load = []
    line = []
    for row in data_rows(out_load):
        kind = row[0]
        a, b, vz, idz = map(float, row[1:])
        load.append({"vin_V": a, "il_mA": b, "vz_V": vz, "iz_mA": -idz * 1000.0})
    for row in data_rows(out_line):
        kind = row[0]
        a, b, vz, idz = map(float, row[1:])
        line.append({"il_mA": a, "vin_V": b, "vz_V": vz, "iz_mA": -idz * 1000.0})
    write_csv(
        RESULTS / "regulation_load.csv",
        ["vin_V", "il_mA", "vz_V", "iz_mA"],
        [[f"{r['vin_V']:.1f}", f"{r['il_mA']:.1f}", f"{r['vz_V']:.4f}", f"{r['iz_mA']:.2f}"] for r in load],
    )
    write_csv(
        RESULTS / "regulation_line.csv",
        ["il_mA", "vin_V", "vz_V", "iz_mA"],
        [[f"{r['il_mA']:.0f}", f"{r['vin_V']:.2f}", f"{r['vz_V']:.4f}", f"{r['iz_mA']:.2f}"] for r in line],
    )
    return load, line


def find(row_list: list[dict], **criteria) -> dict:
    def matches(actual, expected) -> bool:
        if isinstance(actual, (int, float)) and isinstance(expected, (int, float)):
            return abs(actual - expected) < 1e-6
        return actual == expected

    return next(r for r in row_list if all(matches(r[k], v) for k, v in criteria.items()))


def main() -> None:
    RESULTS.mkdir(exist_ok=True)

    iv = simulate_iv()
    work = simulate_workpoints()
    sweep = simulate_rs_sweep()
    load, line = simulate_regulation()
    simulate_corner_tables()

    # Model calibration check from the IV sweep
    calib = {}
    for unit, _bv in UNITS:
        pts = {int(r["iz_mA"]): r["vz_V"] for r in iv if r["unit"] == unit}
        zzt = (pts[6] - pts[4]) / 0.002
        calib[unit] = {"vz_1mA": pts[1], "vz_5mA": pts[5], "vz_100mA": pts[100], "zzt_5mA_Ohm": zzt}

    pair_nom = analytic_window(VZ_NOM)
    pair_min = analytic_window(VZ_MIN)
    pair_max = analytic_window(VZ_MAX)

    e12 = [82, 91, 100, 120, 150, 180, 220, 240, 270]
    in_conservative = [r for r in e12 if pair_max[0] <= r <= pair_max[1]]

    # Simulated windows per Vz unit (1 ohm resolution on the sweep grid)
    boundaries = []
    for unit, bv in UNITS:
        reg = [r for r in sweep if r["corner"] == "reg" and r["unit"] == unit]
        pwr = [r for r in sweep if r["corner"] == "pwr" and r["unit"] == unit]
        reg_ok = [r["rs_Ohm"] for r in reg if r["iz_mA"] >= IZT * 1000.0]
        pwr_ok = [r["rs_Ohm"] for r in pwr if r["pz_mW"] <= PZ_MAX * 1000.0]
        boundaries.append(
            {
                "unit": unit,
                "bv_V": bv,
                "rs_lower_pwr_Ohm": min(pwr_ok),
                "rs_upper_reg_Ohm": max(reg_ok),
                "window_Ohm": f"{min(pwr_ok):.0f} ~ {max(reg_ok):.0f}",
            }
        )
    write_csv(
        RESULTS / "boundaries.csv",
        ["unit", "bv_V", "rs_lower_pwr_Ohm", "rs_upper_reg_Ohm", "window_Ohm"],
        [[b["unit"], f"{b['bv_V']:.2f}", f"{b['rs_lower_pwr_Ohm']:.0f}", f"{b['rs_upper_reg_Ohm']:.0f}", b["window_Ohm"]] for b in boundaries],
    )

    # Nominal unit, Rs=150, four corner work points (analytic fixed-Vz vs SPICE)
    def analytic_point(vin: float, il: float, rs: float = RS_PICK) -> dict[str, float | bool]:
        ir = (vin - VZ_NOM) / rs
        iz = ir - il
        return {
            "ir_mA": ir * 1000.0,
            "iz_mA": iz * 1000.0,
            "pz_mW": VZ_NOM * iz * 1000.0,
            "pr_mW": (vin - VZ_NOM) * ir * 1000.0,
            "regulated": iz >= IZT and iz <= PZ_MAX / VZ_NOM,
        }

    corners = [
        ("worst_reg", VIN_MIN, IL_MAX * 1000.0),
        ("worst_pwr", VIN_MAX, 0.0),
        ("nom_load", VIN_NOM, IL_MAX * 1000.0),
        ("nom_open", VIN_NOM, 0.0),
    ]
    workpoints_summary = []
    for name, vin, il_ma in corners:
        sim = find(work, unit="nom", rs_Ohm=RS_PICK, il_mA=il_ma, vin_V=vin)
        ana = analytic_point(vin, il_ma / 1000.0)
        workpoints_summary.append(
            {
                "name": name,
                "vin_V": vin,
                "il_mA": il_ma,
                "analytic": ana,
                "spice": {
                    "vz_V": sim["vz_V"],
                    "ir_mA": sim["ir_mA"],
                    "iz_mA": sim["iz_mA"],
                    "pz_mW": sim["pz_mW"],
                    "pr_mW": sim["pr_mW"],
                    "regulated": sim["regulated"],
                },
            }
        )

    # Tolerance corners across all Vz units and Rs=150 +/-5%
    worst_iz_row = min(work, key=lambda r: r["iz_mA"])
    worst_pz_row = max(work, key=lambda r: r["pz_mW"])
    worst_pr_row = max(work, key=lambda r: r["pr_mW"])
    worst_vz_max_row = max(work, key=lambda r: r["vz_V"])
    worst_vz_min_row = min(work, key=lambda r: r["vz_V"])
    fields = ["unit", "rs_Ohm", "il_mA", "vin_V", "vz_V", "iz_mA", "pz_mW", "pr_mW"]
    tolerance_corners = {
        "rs_values_Ohm": RS_VALUES,
        "total_points": len(work),
        "regulated_points": sum(1 for r in work if r["regulated"]),
        "worst_iz": {k: worst_iz_row[k] for k in fields},
        "worst_pz": {k: worst_pz_row[k] for k in fields},
        "worst_pr": {k: worst_pr_row[k] for k in fields},
        "vz_max": {k: worst_vz_max_row[k] for k in fields},
        "vz_min": {k: worst_vz_min_row[k] for k in fields},
    }

    # Load/line regulation summaries
    def endpoints(xs: list[dict[str, float]], key: str, value: float) -> dict[str, float]:
        return min(xs, key=lambda r: abs(r[key] - value))

    reg_summary = {}
    for vin in [10.8, 12.0, 13.2]:
        sub = [r for r in load if abs(r["vin_V"] - vin) < 1e-6]
        lo = endpoints(sub, "il_mA", 0.0)
        hi = endpoints(sub, "il_mA", 20.0)
        reg_summary[f"load@{vin:.1f}V"] = {
            "vz_open_V": lo["vz_V"],
            "vz_20mA_V": hi["vz_V"],
            "delta_mV": (lo["vz_V"] - hi["vz_V"]) * 1000.0,
            "iz_open_mA": lo["iz_mA"],
            "iz_20mA_mA": hi["iz_mA"],
        }
    for il in [0.0, 20.0]:
        sub = [r for r in line if abs(r["il_mA"] - il) < 1e-6]
        lo = endpoints(sub, "vin_V", VIN_MIN)
        hi = endpoints(sub, "vin_V", VIN_MAX)
        reg_summary[f"line@{il:.0f}mA"] = {
            "vz_10.8V_V": lo["vz_V"],
            "vz_13.2V_V": hi["vz_V"],
            "delta_mV": (hi["vz_V"] - lo["vz_V"]) * 1000.0,
            "iz_10.8V_mA": lo["iz_mA"],
            "iz_13.2V_mA": hi["iz_mA"],
        }

    # Incremental divider check with datasheet Zzt at 5 mA (upper bound)
    delta_iz = IL_MAX
    dvo_load_upper = delta_iz * ZZT
    dvo_with_rs = delta_iz * (ZZT * RS_PICK) / (ZZT + RS_PICK)

    # Second device comparison using each datasheet's own IZT criterion
    # onsemi 1N4733A (1N4728A-1N4758A, Publication 1N4736AT/D Rev.10)
    n4733 = {"vz": 5.1, "izt": 0.049, "ptot": 1.0}
    n4733_lower = (VIN_MAX - n4733["vz"]) / (n4733["ptot"] / n4733["vz"])
    n4733_upper = (VIN_MIN - n4733["vz"]) / (n4733["izt"] + IL_MAX)

    metrics = {
        "source": "Vishay BZX55 series datasheet, Document 85604 Rev.2.0 (07-Nov-2024)",
        "model": {
            "description": "single reverse diode calibrated to Vz(5mA)=5.1V and Zzt(5mA)=35 ohm; BV shifted +/-0.30V for Vz tolerance",
            "bv_units_V": {name: val for name, val in UNITS},
            "args": MODEL_ARGS,
            "calibration": calib,
        },
        "constraints": {
            "vinMin_V": VIN_MIN,
            "vinMax_V": VIN_MAX,
            "ilMax_mA": IL_MAX * 1000.0,
            "vzNom_V": VZ_NOM,
            "vzMin_V": VZ_MIN,
            "vzMax_V": VZ_MAX,
            "izt_mA": IZT * 1000.0,
            "pzMax_mW": PZ_MAX * 1000.0,
            "zzt_Ohm": ZZT,
        },
        "analyticWindow": {
            "nominal_Vz_5.1": {"lower_Ohm": round(pair_nom[0], 1), "upper_Ohm": round(pair_nom[1], 1)},
            "low_Vz_4.8": {"lower_Ohm": round(pair_min[0], 1), "upper_Ohm": round(pair_min[1], 1)},
            "high_Vz_5.4": {"lower_Ohm": round(pair_max[0], 1), "upper_Ohm": round(pair_max[1], 1)},
            "conservative_window_Ohm": f"{pair_max[0]:.1f} ~ {pair_max[1]:.1f}",
            "e12_candidates": in_conservative,
            "rs_picked_Ohm": RS_PICK,
            "rs_picked_tolerance_Ohm": RS_VALUES,
        },
        "simulatedWindows": boundaries,
        "workPoints": workpoints_summary,
        "toleranceCorners": tolerance_corners,
        "regulation": {
            "curves": reg_summary,
            "theoretical": {
                "deltaIz_mA": delta_iz * 1000.0,
                "zzt_Ohm": ZZT,
                "deltaVz_upper_mV": dvo_load_upper * 1000.0,
                "deltaVz_with_rs_mV": dvo_with_rs * 1000.0,
            },
        },
        "comparison_1N4733A": {
            "izt_mA": n4733["izt"] * 1000.0,
            "ptot_W": n4733["ptot"],
            "lower_Ohm": n4733_lower,
            "upper_Ohm": n4733_upper,
        },
        "counts": {
            "iv_points": len(iv),
            "workpoint_rows": len(work),
            "rs_sweep_rows": len(sweep),
            "regulation_points": len(load) + len(line),
        },
    }
    (RESULTS / "metrics.json").write_text(json.dumps(metrics, indent=2, ensure_ascii=False) + "\n", encoding="utf-8")

    # Human-readable summary for the terminal transcript (public/shots/.../run1.log)
    print("BZX55C5V1 zener shunt regulator: analytic window + ngspice-47 DC sweep")
    print(f"model: BV=5.08V IBV=5mA N=6 RS=4 -> Vz(5mA)={calib['nom']['vz_5mA']:.4f}V, Zzt(4-6mA delta)={calib['nom']['zzt_5mA_Ohm']:.1f}ohm")
    print(f"analytic window (Vz=5.1V): Rs = {pair_nom[0]:.1f} ~ {pair_nom[1]:.1f} ohm")
    print(f"conservative window (Vz=5.4V): Rs = {pair_max[0]:.1f} ~ {pair_max[1]:.1f} ohm; E12 inside: {in_conservative}")
    print(f"picked Rs = 150 ohm, +/-5% -> {RS_VALUES[0]} ~ {RS_VALUES[2]} ohm; {len(work)} simulated points")
    for b in boundaries:
        print(f"spice window [{b['unit']:>4} Vz unit]: Rs = {b['rs_lower_pwr_Ohm']:.0f} ~ {b['rs_upper_reg_Ohm']:.0f} ohm")
    for wp in workpoints_summary:
        sp = wp["spice"]
        print(
            f"{wp['name']:<9} {wp['vin_V']:4.1f}V {wp['il_mA']:2.0f}mA: "
            f"Vz={sp['vz_V']:.3f}V Ir={sp['ir_mA']:4.1f}mA Iz={sp['iz_mA']:4.1f}mA "
            f"Pz={sp['pz_mW']:5.1f}mW Pr={sp['pr_mW']:5.1f}mW"
        )
    print(
        f"tolerance corners: {tolerance_corners['regulated_points']}/{len(work)} regulated "
        f"(3 Vz units x Rs {RS_VALUES[0]}/{RS_VALUES[1]}/{RS_VALUES[2]} x 4 corners)"
    )
    print(
        f"worst Iz={tolerance_corners['worst_iz']['iz_mA']:.1f}mA ({tolerance_corners['worst_iz']['unit']} unit, Rs={tolerance_corners['worst_iz']['rs_Ohm']:.1f}); "
        f"worst Pz={tolerance_corners['worst_pz']['pz_mW']:.1f}mW ({tolerance_corners['worst_pz']['unit']} unit, Rs={tolerance_corners['worst_pz']['rs_Ohm']:.1f})"
    )
    print(
        f"worst Pr={tolerance_corners['worst_pr']['pr_mW']:.1f}mW ({tolerance_corners['worst_pr']['unit']} unit, Rs={tolerance_corners['worst_pr']['rs_Ohm']:.1f}); "
        f"Vz range {tolerance_corners['vz_min']['vz_V']:.3f} ~ {tolerance_corners['vz_max']['vz_V']:.3f}V"
    )
    print(
        f"load regulation @12V: {reg_summary['load@12.0V']['delta_mV']:.0f} mV (open -> 20mA); "
        f"line regulation @20mA: {reg_summary['line@20mA']['delta_mV']:.0f} mV (10.8 -> 13.2V)"
    )
    print(
        f"dIz*(Zzt||Rs) upper bound = {dvo_with_rs * 1000.0:.0f} mV; "
        f"simulated load delta at 12V = {reg_summary['load@12.0V']['delta_mV']:.0f} mV"
    )
    print(f"Wrote results/metrics.json and CSV summaries ({len(work)} work points, {len(sweep)} Rs sweep rows)")

if __name__ == "__main__":
    main()
