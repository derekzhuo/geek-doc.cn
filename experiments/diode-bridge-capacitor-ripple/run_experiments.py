#!/usr/bin/env python3
"""Run the four bridge-rectifier cases and extract steady-state metrics.

Only Python's standard library is required. ngspice 47 must be on PATH.
"""

from __future__ import annotations

import csv
import json
import math
import re
import subprocess
from pathlib import Path

ROOT = Path(__file__).resolve().parent
RESULTS = ROOT / "results"
TEMPLATE = ROOT / "bridge_template.cir"
INPUT_RMS = 12.0
INPUT_FREQ = 50.0
WINDOW_START = 1.12
WINDOW_STOP = 1.20
CONDUCTION_THRESHOLD_A = 0.001

CASES = [
    {"id": "c470_r120", "c_uf": 470, "c_spice": "470u", "r_ohm": 120},
    {"id": "c470_r60", "c_uf": 470, "c_spice": "470u", "r_ohm": 60},
    {"id": "c2200_r120", "c_uf": 2200, "c_spice": "2200u", "r_ohm": 120},
    {"id": "c2200_r60", "c_uf": 2200, "c_spice": "2200u", "r_ohm": 60},
]

CURRENT_NAMES = ["i(@d1[id])", "i(@d2[id])", "i(@d3[id])", "i(@d4[id])"]


def read_raw(path: Path) -> dict[str, list[float]]:
    """Parse the ASCII rawfile written by ngspice ('set filetype=ascii')."""
    lines = path.read_text().splitlines()
    var_count = None
    point_count = None
    variables: list[str] = []
    values_index = None

    for index, line in enumerate(lines):
        if line.startswith("No. Variables:"):
            var_count = int(line.split(":", 1)[1])
        elif line.startswith("No. Points:"):
            point_count = int(line.split(":", 1)[1])
        elif line.startswith("\t") and len(variables) < (var_count or 10**9):
            parts = line.split()
            if len(parts) >= 3 and parts[0].isdigit():
                variables.append(parts[1])
        elif line.strip() == "Values:":
            values_index = index + 1
            break

    if not var_count or not point_count or values_index is None:
        raise ValueError(f"Invalid rawfile header: {path}")
    if len(variables) != var_count:
        raise ValueError(f"Expected {var_count} variables, got {variables}")

    tokens = " ".join(lines[values_index:]).split()
    stride = var_count + 1  # point index followed by var_count values
    if len(tokens) != point_count * stride:
        raise ValueError(
            f"Rawfile token count mismatch: {len(tokens)} vs "
            f"{point_count * stride}"
        )

    columns: dict[str, list[float]] = {name: [] for name in variables}
    for point in range(point_count):
        block = tokens[point * stride : (point + 1) * stride]
        if int(block[0]) != point:
            raise ValueError(f"Unexpected point index {block[0]} at {point}")
        for name, token in zip(variables, block[1:]):
            columns[name].append(float(token))
    return columns


def window(data: dict[str, list[float]]) -> list[int]:
    return [
        i
        for i, t in enumerate(data["time"])
        if WINDOW_START - 1e-10 <= t <= WINDOW_STOP + 1e-10
    ]


def trapezoid_mean(xs: list[float], ys: list[float]) -> float:
    area = 0.0
    for i in range(len(xs) - 1):
        area += (ys[i] + ys[i + 1]) * 0.5 * (xs[i + 1] - xs[i])
    return area / (xs[-1] - xs[0])


def crossing_time(
    t0: float, y0: float, t1: float, y1: float, level: float
) -> float:
    if y1 == y0:
        return t0
    return t0 + (level - y0) * (t1 - t0) / (y1 - y0)


def conduction_metrics(
    time: list[float], current: list[float], indices: list[int]
) -> dict[str, float | int]:
    """Measure complete D1 pulses above 1 mA within the four-cycle window."""
    times = [time[i] for i in indices]
    amps = [current[i] for i in indices]
    above = [value > CONDUCTION_THRESHOLD_A for value in amps]
    widths: list[float] = []
    starts: list[float] = []
    ends: list[float] = []

    i = 0
    while i < len(amps):
        if not above[i]:
            i += 1
            continue
        start = i
        while i + 1 < len(amps) and above[i + 1]:
            i += 1
        stop = i
        if start == 0 or stop == len(amps) - 1:
            i += 1
            continue

        t_start = crossing_time(
            times[start - 1],
            amps[start - 1],
            times[start],
            amps[start],
            CONDUCTION_THRESHOLD_A,
        )
        t_stop = crossing_time(
            times[stop],
            amps[stop],
            times[stop + 1],
            amps[stop + 1],
            CONDUCTION_THRESHOLD_A,
        )
        widths.append(t_stop - t_start)
        starts.append((t_start % (1.0 / INPUT_FREQ)) * 360.0 * INPUT_FREQ)
        ends.append((t_stop % (1.0 / INPUT_FREQ)) * 360.0 * INPUT_FREQ)
        i += 1

    if not widths:
        raise ValueError("No complete D1 conduction pulse found")

    return {
        "pulse_count": len(widths),
        "ton_ms": 1000.0 * sum(widths) / len(widths),
        "conduction_angle_deg": 360.0
        * INPUT_FREQ
        * sum(widths)
        / len(widths),
        "start_angle_deg": sum(starts) / len(starts),
        "end_angle_deg": sum(ends) / len(ends),
    }


def measure(case: dict, data: dict[str, list[float]]) -> dict[str, float | int]:
    indices = window(data)
    if len(indices) < 100:
        raise ValueError("Steady-state window has too few samples")

    time = [data["time"][i] for i in indices]
    vout = [data["v(out)"][i] for i in indices]
    vmean = trapezoid_mean(time, vout)
    ripple = max(vout) - min(vout)
    iout_mean = vmean / case["r_ohm"]

    conduction = conduction_metrics(data["time"], data[CURRENT_NAMES[0]], indices)
    diode_peak = max(
        max(data[name][i] for i in indices) for name in CURRENT_NAMES
    )

    ac1 = [data["v(ac1)"][i] for i in indices]
    ac2 = [data["v(ac2)"][i] for i in indices]
    reverse_voltages = {
        "D1": [a - v for a, v in zip(ac1, vout)],
        "D2": [a - v for a, v in zip(ac2, vout)],
        "D3": [-a for a in ac1],
        "D4": [-a for a in ac2],
    }
    vr_by_diode = {
        name: -min(values) for name, values in reverse_voltages.items()
    }

    capacitance = case["c_uf"] * 1e-6
    ripple_formula = iout_mean / (2.0 * INPUT_FREQ * capacitance)
    off_time_s = 1.0 / (2.0 * INPUT_FREQ) - conduction["ton_ms"] / 1000.0
    ripple_formula_toff = iout_mean * off_time_s / capacitance

    cycle_maxima = []
    cycle_means = []
    for cycle in range(4):
        start = WINDOW_START + cycle / INPUT_FREQ
        stop = start + 1.0 / INPUT_FREQ
        cycle_t = []
        cycle_v = []
        for local_i, t in enumerate(time):
            if start - 1e-10 <= t <= stop + 1e-10:
                cycle_t.append(t)
                cycle_v.append(vout[local_i])
        if not cycle_t:
            continue
        cycle_maxima.append(max(cycle_v))
        cycle_means.append(trapezoid_mean(cycle_t, cycle_v))

    return {
        **case,
        "vout_avg_V": vmean,
        "vout_min_V": min(vout),
        "vout_max_V": max(vout),
        "iout_avg_A": iout_mean,
        "ripple_pp_V": ripple,
        "ripple_formula_V": ripple_formula,
        "ripple_formula_toff_V": ripple_formula_toff,
        "ripple_over_formula": ripple / ripple_formula,
        "cycle_vmax_spread_V": max(cycle_maxima) - min(cycle_maxima),
        "cycle_vmean_spread_V": max(cycle_means) - min(cycle_means),
        **conduction,
        "idiode_peak_A": diode_peak,
        "ipeak_over_iout": diode_peak / iout_mean,
        "vreverse_D1_V": vr_by_diode["D1"],
        "vreverse_max_V": max(vr_by_diode.values()),
    }


def ngspice_version() -> str:
    completed = subprocess.run(
        ["ngspice", "--version"], text=True, capture_output=True, check=True
    )
    match = re.search(r"ngspice-(\S+)", completed.stdout)
    return match.group(1) if match else "unknown"


def main() -> None:
    RESULTS.mkdir(exist_ok=True)
    print("$ python3 run_experiments.py", flush=True)
    print(
        f"Fixed input: {INPUT_RMS:g} Vrms, {INPUT_FREQ:g} Hz; "
        "generic teaching diode at 27 C",
        flush=True,
    )
    version = ngspice_version()
    print(f"ngspice {version}; measurement window {WINDOW_START}-{WINDOW_STOP} s", flush=True)

    template = TEMPLATE.read_text()
    rows = []
    for case in CASES:
        raw_path = RESULTS / f"{case['id']}.raw"
        cir_path = RESULTS / f"{case['id']}.cir"
        log_path = RESULTS / f"{case['id']}.log"
        netlist = (
            template.replace("__CVAL__", case["c_spice"])
            .replace("__RLOAD__", str(case["r_ohm"]))
            .replace("__RAW__", f"results/{case['id']}.raw")
        )
        cir_path.write_text(netlist)
        command = ["ngspice", "-b", f"results/{case['id']}.cir"]
        completed = subprocess.run(command, cwd=ROOT, text=True, capture_output=True)
        log_path.write_text(
            "$ " + " ".join(command) + "\n" + completed.stdout + completed.stderr
        )
        if completed.returncode != 0 or "Error:" in completed.stdout + completed.stderr:
            raise RuntimeError(f"ngspice failed for {case['id']}; see {log_path}")
        data = read_raw(raw_path)
        row = measure(case, data)
        rows.append(row)
        print(
            f"{case['id']}: Vout={row['vout_avg_V']:.4f} V, "
            f"Vripple={row['ripple_pp_V']:.4f} V, "
            f"ton={row['ton_ms']:.4f} ms, "
            f"angle={row['conduction_angle_deg']:.2f} deg, "
            f"Idpeak={row['idiode_peak_A']:.4f} A, "
            f"VRmax={row['vreverse_max_V']:.3f} V",
            flush=True,
        )

    fieldnames = list(rows[0].keys())
    with (RESULTS / "metrics.csv").open("w", newline="") as handle:
        writer = csv.DictWriter(handle, fieldnames=fieldnames, lineterminator="\n")
        writer.writeheader()
        writer.writerows(rows)

    metadata = {
        "ngspice_version": version,
        "input_rms_V": INPUT_RMS,
        "input_peak_V": INPUT_RMS * math.sqrt(2.0),
        "input_freq_Hz": INPUT_FREQ,
        "ripple_freq_Hz": 2.0 * INPUT_FREQ,
        "temperature_C": 27,
        "window_s": [WINDOW_START, WINDOW_STOP],
        "conduction_threshold_A": CONDUCTION_THRESHOLD_A,
        "diode_model": {
            "name": "DGENERIC",
            "type": "generic teaching model; not a specific diode part",
            "Is": "1e-9 A",
            "N": 1.7,
            "Rs": "0.05 ohm",
            "Cjo": "50 pF",
            "Vj": "0.7 V",
            "M": 0.333,
            "tt": "0 s",
        },
        "cases": rows,
    }
    (RESULTS / "metrics.json").write_text(
        json.dumps(metadata, ensure_ascii=False, indent=2) + "\n"
    )
    print("Wrote results/metrics.csv", flush=True)


if __name__ == "__main__":
    main()
