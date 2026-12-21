#!/usr/bin/env python3
"""Calculate base resistors and run QNPN operating-point/transient experiments.

Python standard library only. ngspice 47 is expected on PATH.
The transistor is a generic teaching model, not a manufacturer part model.
"""

from __future__ import annotations

import csv
import json
import math
import re
import shutil
import subprocess
from pathlib import Path

ROOT = Path(__file__).resolve().parent
RESULTS = ROOT / "results"
VCC = 5.0
VIN_HIGH = 3.3
RC = 1000.0
VCE_ASSUMED = 0.1
VBE_ASSUMED = 0.8
MODEL = (
    "IS=1e-14 BF=200 NF=1 VAF=100 IKF=50m BR=4 NR=1 "
    "RB=10 RC=1 RE=0.1 CJE=8p VJE=0.75 MJE=0.33 "
    "CJC=4p VJC=0.75 MJC=0.33 TF=0.3n TR=100n"
)
CASES = [
    {"id": "rb5k1", "rb": 5100.0, "forced_beta_target": 10},
    {"id": "rb10k", "rb": 10000.0, "forced_beta_target": 20},
    {"id": "rb150k", "rb": 150000.0, "forced_beta_target": None},
]


def ngspice_version() -> str:
    out = subprocess.run(
        ["ngspice", "--version"], check=True, text=True, capture_output=True
    ).stdout
    match = re.search(r"ngspice-(\S+)", out)
    return match.group(1) if match else "unknown"


def read_raw(path: Path) -> dict[str, list[float]]:
    lines = path.read_text().splitlines()
    var_count = point_count = None
    names: list[str] = []
    values_index = None
    for i, line in enumerate(lines):
        if line.startswith("No. Variables:"):
            var_count = int(line.split(":", 1)[1])
        elif line.startswith("No. Points:"):
            point_count = int(line.split(":", 1)[1])
        elif line.strip() == "Values:":
            values_index = i + 1
            break
        elif line.startswith("\t"):
            fields = line.split()
            if len(fields) >= 3 and fields[0].isdigit():
                names.append(fields[1])
    if not var_count or not point_count or values_index is None:
        raise ValueError(f"Invalid raw file: {path.name}")
    if len(names) != var_count:
        raise ValueError(f"Variable count mismatch in {path.name}: {names}")

    tokens = " ".join(lines[values_index:]).split()
    stride = var_count + 1
    if len(tokens) != point_count * stride:
        raise ValueError(f"Unexpected raw token count in {path.name}")
    data = {name: [] for name in names}
    for point in range(point_count):
        block = tokens[point * stride : (point + 1) * stride]
        if int(block[0]) != point:
            raise ValueError(f"Unexpected point index in {path.name}")
        for name, token in zip(names, block[1:]):
            data[name].append(float(token))
    return data


def first_name(data: dict[str, list[float]], suffix: str) -> str:
    return next(name for name in data if name.endswith(suffix))


def make_netlist(path: Path, rb: float, analysis: str) -> None:
    source = (
        f"VIN in 0 DC {VIN_HIGH}"
        if analysis == "op"
        else "VIN in 0 PULSE(0 3.3 1u 10n 10n 4u 10u)"
    )
    control = (
        f"op\nwrite {analysis}.raw all"
        if analysis == "op"
        else f"run\nwrite {analysis}.raw all"
    )
    netlist = f"""* QNPN switch, {analysis}, RB={rb:g} ohm; generic teaching model
.options reltol=1e-6 abstol=1e-14 vntol=1e-9
VCC vcc 0 {VCC:g}
{source}
RB in b {rb:g}
RC vcc c {RC:g}
Q1 c b e QNPN
VE e 0 0
.model QNPN NPN({MODEL})
.save v(in) v(b) v(c) v(vcc) i(vin) i(vcc) @q1[ib] @q1[ic] @q1[ie]
"""
    if analysis == "tran":
        netlist += ".tran 0.5n 8u 0 0.5n\n"
    netlist += f""".control
set filetype=ascii
{control}
.endc
.end
"""
    path.write_text(netlist)


def run_ngspice(case_dir: Path, analysis: str) -> tuple[str, dict[str, list[float]]]:
    cir = case_dir / f"{analysis}.cir"
    raw = case_dir / f"{analysis}.raw"
    completed = subprocess.run(
        ["ngspice", "-b", cir.name],
        cwd=case_dir,
        text=True,
        capture_output=True,
        check=False,
    )
    (case_dir / f"{analysis}.log").write_text(completed.stdout + completed.stderr)
    if completed.returncode != 0:
        raise RuntimeError(f"ngspice failed in {cir.parent.name}/{analysis}; see log")
    data = read_raw(raw)
    return completed.stdout + completed.stderr, data


def crossing(
    t: list[float], y: list[float], level: float, start: float, direction: str
) -> float:
    for i in range(1, len(t)):
        if t[i] < start:
            continue
        if direction == "up" and y[i - 1] < level <= y[i]:
            fraction = (level - y[i - 1]) / (y[i] - y[i - 1])
            return t[i - 1] + fraction * (t[i] - t[i - 1])
        if direction == "down" and y[i - 1] > level >= y[i]:
            fraction = (y[i - 1] - level) / (y[i - 1] - y[i])
            return t[i - 1] + fraction * (t[i] - t[i - 1])
    raise ValueError(f"No {direction} crossing at {level} after {start}")


def mean_between(t: list[float], y: list[float], lo: float, hi: float) -> float:
    values = [v for x, v in zip(t, y) if lo <= x <= hi]
    if not values:
        raise ValueError("No samples in averaging window")
    return sum(values) / len(values)


def switching_metrics(data: dict[str, list[float]], ib_name: str, ic_name: str):
    t = data["time"]
    vin = data["v(in)"]
    ib = data[ib_name]
    ic = data[ic_name]
    ion = mean_between(t, ic, 4.4e-6, 4.8e-6)
    t_in10 = crossing(t, vin, 0.1 * VIN_HIGH, 0.8e-6, "up")
    t_ic10_on = crossing(t, ic, 0.1 * ion, t_in10, "up")
    t_ic90_on = crossing(t, ic, 0.9 * ion, t_ic10_on, "up")
    t_in90_off = crossing(t, vin, 0.9 * VIN_HIGH, 4.8e-6, "down")
    t_ic90_off = crossing(t, ic, 0.9 * ion, t_in90_off, "down")
    t_ic10_off = crossing(t, ic, 0.1 * ion, t_ic90_off, "down")
    reverse_ib = [
        value
        for x, value in zip(t, ib)
        if t_in90_off <= x <= t_ic10_off
    ]
    return {
        "ic_on_A": ion,
        "td_on_ns": 1e9 * (t_ic10_on - t_in10),
        "tr_on_ns": 1e9 * (t_ic90_on - t_ic10_on),
        "ts_storage_ns": 1e9 * (t_ic90_off - t_in90_off),
        "tf_off_ns": 1e9 * (t_ic10_off - t_ic90_off),
        "toff_ns": 1e9 * (t_ic10_off - t_in90_off),
        "ib_reverse_peak_mA": 1e3 * min(reverse_ib),
        "t_in90_off_us": 1e6 * t_in90_off,
        "t_ic90_off_us": 1e6 * t_ic90_off,
        "t_ic10_off_us": 1e6 * t_ic10_off,
    }


def save_waveform_csv(
    path: Path, data: dict[str, list[float]], ib_name: str, ic_name: str
) -> None:
    columns = [
        "time_us",
        "vin_V",
        "vb_V",
        "vc_V",
        "ib_mA",
        "ic_mA",
    ]
    with path.open("w", newline="") as f:
        writer = csv.writer(f)
        writer.writerow(columns)
        for i, t in enumerate(data["time"]):
            if i % 4 or not 0.8e-6 <= t <= 6.5e-6:
                continue
            writer.writerow(
                [
                    f"{1e6 * t:.6f}",
                    f"{data['v(in)'][i]:.8g}",
                    f"{data['v(b)'][i]:.8g}",
                    f"{data['v(c)'][i]:.8g}",
                    f"{1e3 * data[ib_name][i]:.8g}",
                    f"{1e3 * data[ic_name][i]:.8g}",
                ]
            )


def main() -> None:
    RESULTS.mkdir(exist_ok=True)
    print("$ python3 run_experiments.py")
    version = ngspice_version()
    print(f"ngspice-{version}")
    print("model QNPN: generic teaching NPN, not a manufacturer specification")
    print(f"Vcc={VCC:g} V, Rc={RC:g} ohm, Vin={VIN_HIGH:g} V, T=27 C")

    design = []
    for target in (10, 20):
        ic_target = (VCC - VCE_ASSUMED) / RC
        ib_target = ic_target / target
        rb_calc = (VIN_HIGH - VBE_ASSUMED) / ib_target
        row = {
            "forced_beta_target": target,
            "ic_target_mA": 1e3 * ic_target,
            "ib_target_mA": 1e3 * ib_target,
            "rb_calc_ohm": rb_calc,
            "rb_selected_ohm": 5100.0 if target == 10 else 10000.0,
        }
        design.append(row)
        print(
            f"[design beta={target:2d}] Ic={1e3 * ic_target:.2f} mA, "
            f"Ib={1e3 * ib_target:.3f} mA, Rb_calc={rb_calc:.1f} ohm, "
            f"selected={row['rb_selected_ohm']:.0f} ohm"
        )

    op_rows = []
    tran_rows = []
    for case in CASES:
        case_dir = RESULTS / case["id"]
        case_dir.mkdir(exist_ok=True)
        rb = case["rb"]
        make_netlist(case_dir / "op.cir", rb, "op")
        op_log, op = run_ngspice(case_dir, "op")
        ib_name = first_name(op, "[ib])")
        ic_name = first_name(op, "[ic])")
        op_row = {
            **case,
            "ib_mA": 1e3 * op[ib_name][0],
            "ic_mA": 1e3 * op[ic_name][0],
            "vbe_V": op["v(b)"][0],
            "vce_V": op["v(c)"][0],
            "vbc_V": op["v(b)"][0] - op["v(c)"][0],
            "forced_beta_ic_ib": op[ic_name][0] / op[ib_name][0],
            "prb_mW": 1e3 * (VIN_HIGH - op["v(b)"][0]) * op[ib_name][0],
            "pq_mW": 1e3 * op["v(c)"][0] * op[ic_name][0],
        }
        op_rows.append(op_row)
        print(
            f"[op {case['id']:6s}] Ib={op_row['ib_mA']:.4f} mA "
            f"Ic={op_row['ic_mA']:.4f} mA Vbe={op_row['vbe_V']:.4f} V "
            f"Vce={op_row['vce_V']:.4f} V Vbc={op_row['vbc_V']:.4f} V "
            f"Ic/Ib={op_row['forced_beta_ic_ib']:.2f}"
        )
        (case_dir / "op.raw").unlink()

        make_netlist(case_dir / "tran.cir", rb, "tran")
        tran_log, tran = run_ngspice(case_dir, "tran")
        ib_name = first_name(tran, "[ib])")
        ic_name = first_name(tran, "[ic])")
        sw = switching_metrics(tran, ib_name, ic_name)
        tran_row = {**case, **sw}
        tran_rows.append(tran_row)
        save_waveform_csv(case_dir / "waveform.csv", tran, ib_name, ic_name)
        rows = [
            line
            for line in tran_log.splitlines()
            if "No. of Data Rows" in line or "ngspice-" in line and "done" in line
        ]
        evidence = "; ".join(row.strip() for row in rows)
        print(
            f"[tran {case['id']:6s}] {evidence} | "
            f"td_on={sw['td_on_ns']:.1f} ns tr_on={sw['tr_on_ns']:.1f} ns "
            f"ts={sw['ts_storage_ns']:.1f} ns tf={sw['tf_off_ns']:.1f} ns "
            f"toff={sw['toff_ns']:.1f} ns Ib_rev_peak="
            f"{sw['ib_reverse_peak_mA']:.4f} mA"
        )
        (case_dir / "tran.raw").unlink()

    by_id = {row["id"]: row for row in op_rows + tran_rows}
    for case_id in ("rb5k1", "rb10k"):
        op = next(row for row in op_rows if row["id"] == case_id)
        assert op["vce_V"] < 0.2, f"{case_id} is not in deep saturation"
        assert op["vbc_V"] > 0.4, f"{case_id} collector junction is not forward biased"
    negative = next(row for row in op_rows if row["id"] == "rb150k")
    assert negative["vce_V"] > 0.2 and negative["vbc_V"] < 0
    ts5 = next(row for row in tran_rows if row["id"] == "rb5k1")["ts_storage_ns"]
    ts10 = next(row for row in tran_rows if row["id"] == "rb10k")["ts_storage_ns"]
    ts150 = next(row for row in tran_rows if row["id"] == "rb150k")["ts_storage_ns"]
    assert ts5 > ts10 > ts150, (ts5, ts10, ts150)

    for filename, rows in (
        ("design.csv", design),
        ("op_metrics.csv", op_rows),
        ("switching_metrics.csv", tran_rows),
    ):
        with (RESULTS / filename).open("w", newline="") as f:
            writer = csv.DictWriter(f, fieldnames=list(rows[0]))
            writer.writeheader()
            writer.writerows(rows)
    summary = {
        "ngspice": version,
        "model": {
            "name": "QNPN",
            "kind": "generic teaching NPN",
            "parameters": MODEL,
            "temperature_C": 27,
        },
        "circuit": {"vcc_V": VCC, "vin_high_V": VIN_HIGH, "rc_ohm": RC},
        "design": design,
        "operating_points": op_rows,
        "switching": tran_rows,
        "definitions": {
            "td_on": "Vin rising 10% to Ic rising 10% of steady on-current",
            "tr_on": "Ic rising 10% to 90% of steady on-current",
            "ts_storage": "Vin falling 90% to Ic falling 90% of on-current",
            "tf_off": "Ic falling 90% to 10% of on-current",
            "toff": "Vin falling 90% to Ic falling 10% of on-current",
        },
    }
    (RESULTS / "metrics.json").write_text(
        json.dumps(summary, ensure_ascii=False, indent=2) + "\n"
    )
    print("checks: both overdriven cases saturated; 150k case active; ts5k1 > ts10k > ts150k")
    print("CSV/JSON written under results/")


if __name__ == "__main__":
    main()
