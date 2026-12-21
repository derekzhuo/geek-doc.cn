#!/usr/bin/env python3
"""Run forward and reverse DC sweeps for the diode operating-point article.

Only Python's standard library and ngspice are required. The model is a
documented teaching model; the datasheet values are ratings, not model fits.
"""

from __future__ import annotations

import csv
import json
import re
import shutil
import subprocess
from pathlib import Path

ROOT = Path(__file__).resolve().parent
RESULTS = ROOT / "results"
GENERATED = RESULTS / "generated"
LOGS = RESULTS / "logs"
MODEL = (ROOT / "model.inc").read_text()
NGSPICE = shutil.which("ngspice") or "/usr/local/bin/ngspice"
TEMPERATURES = (-40, 25, 85)
TARGET_CURRENTS_A = (0.010, 0.100, 1.000)
REVERSE_TEST_V = 50.0
BREAKDOWN_CURRENT_A = 0.001

OPTIONS = ".options reltol=1e-6 abstol=1e-14 vntol=1e-9 itl1=500\n"

DATASHEET = {
    "manufacturer": "Diodes Incorporated",
    "family": "1N4001-1N4007",
    "document": "DS28002 Rev. 11-3",
    "date": "2024-07",
    "url": "https://www.diodes.com/assets/Datasheets/ds28002.pdf",
    "values": {
        "VRRM_1N4001_V": 50,
        "VRRM_family_range_V": [50, 1000],
        "IFAV_A": 1.0,
        "IFAV_condition": "TA=75 C, leads maintained at ambient 9.5 mm from case",
        "VFM_max_V_at_1A": 1.0,
        "IRM_max_uA_at_25C": 5.0,
        "IRM_max_uA_at_100C": 50.0,
        "IRM_condition": "at rated DC blocking voltage",
        "RthetaJA_typical_K_per_W": 100,
        "TJ_max_C": 150,
    },
}


def ngspice_version() -> str:
    output = subprocess.run(
        [NGSPICE, "--version"], capture_output=True, text=True, check=True
    ).stdout
    match = re.search(r"ngspice-(\d+)", output)
    return f"ngspice-{match.group(1)}" if match else "ngspice (version not parsed)"


def run_netlist(name: str, body: str) -> tuple[list[list[float]], str]:
    netlist = GENERATED / f"{name}.cir"
    log = LOGS / f"{name}.log"
    netlist.write_text(body)
    process = subprocess.run(
        [NGSPICE, "-b", str(netlist)],
        cwd=ROOT,
        capture_output=True,
        text=True,
        timeout=90,
    )
    output = process.stdout + process.stderr
    log.write_text(output)
    if process.returncode != 0:
        raise RuntimeError(f"ngspice failed for {name}; see {log}")

    rows: list[list[float]] = []
    for line in output.splitlines():
        parts = line.split()
        if len(parts) < 3 or not parts[0].isdigit():
            continue
        try:
            values = [float(part) for part in parts[1:]]
        except ValueError:
            continue
        rows.append(values)
    if not rows:
        raise RuntimeError(f"No .print rows parsed for {name}; see {log}")
    return rows, output


def forward_netlist(temp_c: int) -> str:
    return f"""* Forward DC current sweep, Tj={temp_c} C
I1 0 a DC 0
D1 a 0 DRECT1A
{MODEL}.temp {temp_c}
{OPTIONS}.dc I1 0.005 1.0 0.005
.print dc v(a) @d1[id]
.end
"""


def reverse_netlist(temp_c: int) -> str:
    return f"""* Reverse voltage sweep, 1N4001-rated 50 V is a checkpoint only
Vr r 0 DC 0
D1 0 r DRECT1A
{MODEL}.temp {temp_c}
{OPTIONS}.dc Vr 0 80 0.1
.print dc v(r) @d1[id]
.end
"""


def find_row(rows: list[list[float]], sweep: float) -> list[float]:
    for row in rows:
        if abs(row[0] - sweep) < 1e-8 * max(1.0, abs(sweep)):
            return row
    raise ValueError(f"Missing sweep point {sweep}")


def crossing_x(x0: float, y0: float, x1: float, y1: float, target_y: float) -> float:
    if y1 == y0:
        return x0
    return x0 + (target_y - y0) * (x1 - x0) / (y1 - y0)


def write_csv(path: Path, fieldnames: list[str], rows: list[dict]) -> None:
    with path.open("w", newline="") as handle:
        writer = csv.DictWriter(handle, fieldnames=fieldnames)
        writer.writeheader()
        writer.writerows(rows)


def main() -> None:
    GENERATED.mkdir(parents=True, exist_ok=True)
    LOGS.mkdir(parents=True, exist_ok=True)
    version = ngspice_version()
    forward_points: list[dict] = []
    forward_iv: list[dict] = []
    reverse_points: list[dict] = []
    reverse_iv: list[dict] = []

    print("$ python3 run_experiments.py")
    print("Diode forward drop, reverse leakage and power")
    print(f"simulator: {version}")
    print("model: DRECT1A teaching model; Is=1e-9 A, N=1.7, Rs=0.05 ohm")
    print("       BV=75 V, IBV=1u A, XTI=3, EG=1.11; tt=0")
    print("       Cjo=50 pF, Vj=0.7 V, M=0.333; fixed Tj, no self-heating")
    print("forward sweep: IF=5 mA to 1 A; reverse sweep: VR=0 to 80 V")
    print("datasheet example: Diodes Inc. DS28002 Rev. 11-3 (2024-07), 1N4001")
    print("       VRRM=50 V, VRMS=35 V; family VRRM=50 to 1000 V")
    print("       VFM<=1.0 V at IF=1 A; IRM<=5 uA at 25 C")
    print("       IRM<=50 uA at 100 C and rated blocking voltage")
    print("       IO=1.0 A at TA=75 C, leads 9.5 mm from case")
    print("       RthetaJA=100 K/W typical; TJmax=150 C")
    print("       typical curves: TJ=25 C, pulse 300 us, duty cycle 2%")
    print()
    print("Tj(C)  IF(mA)  Vf(V)    P(mW)   dVf vs 25C(mV)")

    for temp in TEMPERATURES:
        rows, _ = run_netlist(f"forward_{temp}", forward_netlist(temp))
        for row in rows:
            current = row[0]
            voltage = row[-2]
            forward_iv.append(
                {
                    "temp_c": temp,
                    "current_a": f"{current:.9g}",
                    "vf_v": f"{voltage:.9g}",
                    "power_w": f"{current * voltage:.9g}",
                }
            )
        for current in TARGET_CURRENTS_A:
            row = find_row(rows, current)
            voltage = row[-2]
            power_mw = current * voltage * 1000
            forward_points.append(
                {
                    "temp_c": temp,
                    "current_a": f"{current:.6g}",
                    "vf_v": f"{voltage:.9f}",
                    "power_w": f"{current * voltage:.9f}",
                    "diode_model_current_a": f"{row[-1]:.9g}",
                }
            )

    for point in forward_points:
        temp = int(point["temp_c"])
        current = float(point["current_a"])
        voltage = float(point["vf_v"])
        if temp == 25:
            delta = 0.0
        elif temp == -40:
            v25 = next(
                float(p["vf_v"])
                for p in forward_points
                if int(p["temp_c"]) == 25
                and float(p["current_a"]) == current
            )
            delta = (voltage - v25) * 1000
        else:
            v25 = next(
                float(p["vf_v"])
                for p in forward_points
                if int(p["temp_c"]) == 25
                and float(p["current_a"]) == current
            )
            delta = (voltage - v25) * 1000
        print(
            f"{temp:>5}  {current * 1000:>7.0f}  {voltage:.6f}  "
            f"{current * voltage * 1000:7.2f}  {delta:+8.1f}"
        )

    print()
    print("Reverse checkpoint VR=50 V (1N4001 repetitive rating; model is not 1N4001)")
    print("Tj(C)  Ir(nA)   Pr(uW)   model Vbr at |Ir|=1 mA (V)")

    for temp in TEMPERATURES:
        rows, _ = run_netlist(f"reverse_{temp}", reverse_netlist(temp))
        for row in rows:
            voltage = row[0]
            current = abs(row[-1])
            reverse_iv.append(
                {
                    "temp_c": temp,
                    "vr_v": f"{voltage:.9g}",
                    "ir_a": f"{current:.9g}",
                }
            )
        row50 = find_row(rows, REVERSE_TEST_V)
        ir50 = abs(row50[-1])

        vbr = None
        for previous, current_row in zip(rows, rows[1:]):
            i0, i1 = abs(previous[-1]), abs(current_row[-1])
            if i0 < BREAKDOWN_CURRENT_A <= i1:
                vbr = crossing_x(
                    previous[0], i0, current_row[0], i1, BREAKDOWN_CURRENT_A
                )
                break
        reverse_points.append(
            {
                "temp_c": temp,
                "vr_v": REVERSE_TEST_V,
                "ir50_a": f"{ir50:.9g}",
                "pr50_w": f"{REVERSE_TEST_V * ir50:.9g}",
                "vbr_1ma_v": "" if vbr is None else f"{vbr:.6f}",
            }
        )
        vbr_text = "not reached" if vbr is None else f"{vbr:.4f}"
        print(
            f"{temp:>5}  {ir50 * 1e9:8.3f}  {50 * ir50 * 1e6:8.3f}  "
            f"{vbr_text:>12}"
        )

    print()
    print("First-order thermal worksheet using datasheet typical RthetaJA=100 K/W")
    print("Tj_rise(K)=P*RthetaJA; this is not a coupled electrothermal simulation")
    for current in TARGET_CURRENTS_A:
        point25 = next(
            p
            for p in forward_points
            if int(p["temp_c"]) == 25 and float(p["current_a"]) == current
        )
        p = float(point25["power_w"])
        print(f"IF={current * 1000:.0f} mA, P(25 C)={p:.4f} W, deltaT={100 * p:.1f} K")

    write_csv(
        RESULTS / "forward_points.csv",
        ["temp_c", "current_a", "vf_v", "power_w", "diode_model_current_a"],
        forward_points,
    )
    write_csv(
        RESULTS / "forward_iv.csv",
        ["temp_c", "current_a", "vf_v", "power_w"],
        forward_iv,
    )
    write_csv(
        RESULTS / "reverse_points.csv",
        ["temp_c", "vr_v", "ir50_a", "pr50_w", "vbr_1ma_v"],
        reverse_points,
    )
    write_csv(
        RESULTS / "reverse_iv.csv", ["temp_c", "vr_v", "ir_a"], reverse_iv
    )
    summary = {
        "simulator": version,
        "model": {
            "name": "DRECT1A",
            "type": "explicit teaching model, not a vendor or measured model",
            "parameters": {
                "Is": "1e-9 A",
                "N": 1.7,
                "Rs": "0.05 ohm",
                "Cjo": "50 pF",
                "Vj": "0.7 V",
                "M": 0.333,
                "tt": "0 s",
                "BV": "75 V",
                "IBV": "1 uA",
                "XTI": 3,
                "EG": 1.11,
            },
            "temperature": "fixed junction temperature; no self-heating",
        },
        "datasheet": DATASHEET,
        "forward_points": forward_points,
        "reverse_points": reverse_points,
    }
    (RESULTS / "metrics.json").write_text(
        json.dumps(summary, ensure_ascii=False, indent=2) + "\n"
    )
    print()
    print(f"Wrote {len(forward_iv)} forward sweep rows and {len(reverse_iv)} reverse sweep rows")
    print("CSV and JSON summaries are in results/")


if __name__ == "__main__":
    main()
