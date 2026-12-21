#!/usr/bin/env python3
"""Run Sky130 beta-multiplier startup transients with ngspice."""

import csv
import json
import math
import os
import re
import statistics
import subprocess
from datetime import date
from pathlib import Path

ROOT = Path(__file__).resolve().parent
RESULTS = ROOT / "results"
GENERATED = RESULTS / "generated"
LOGS = RESULTS / "logs"
DATA = RESULTS / "data"
for directory in (RESULTS, GENERATED, LOGS, DATA):
    directory.mkdir(parents=True, exist_ok=True)

PDK_ROOT = Path(os.environ.get("SKYWATER_PDK_ROOT", "/opt/skywater-pdk")).expanduser().resolve()
MODEL_ROOT = PDK_ROOT / "libraries/sky130_fd_pr/latest"
MODEL_INCLUDES = f"""
.include "{MODEL_ROOT / 'models/corners/tt.spice'}"
.include "{MODEL_ROOT / 'models/r+c/res_typical__cap_typical.spice'}"
.include "{MODEL_ROOT / 'models/r+c/res_typical__cap_typical__lin.spice'}"
""".strip()

RAMPS = (("fast", 1.8e-6), ("medium", 180e-6), ("slow", 18e-3))
TEMPERATURES = (-40, 27, 85)


def circuit(*, temp, vdd, startup, cp, ic="", uic=False, tstop, tstep, output):
    start_gate = "st" if startup else "0"
    cp_line = f"Cp p 0 {cp:.12g}" if cp > 0 else "* No explicit p-to-ground capacitor"
    ic_line = f".ic {ic}" if ic else "* Operating point computed before transient"
    uic_token = " uic" if uic else ""
    return f"""* Beta-multiplier startup experiment: {output}
* Sky130 TT; scale=1e-6 means W/L and resistor l are in micrometres.
{MODEL_INCLUDES}
.options scale=1e-6 reltol=1e-6 abstol=1e-14 vntol=1e-7
.temp {temp}
{ic_line}
Vdd vdd 0 {vdd}
Vleft n nl 0
Vright p ndr 0
XMPL nl p vdd vdd sky130_fd_pr__pfet_01v8 W=20 L=1
XMPR p p vdd vdd sky130_fd_pr__pfet_01v8 W=20 L=1
XMNL n n 0 0 sky130_fd_pr__nfet_01v8 W=4 L=2
XMNR ndr n s 0 sky130_fd_pr__nfet_01v8 W=16 L=2
XRS s 0 0 sky130_fd_pr__res_xhigh_po_0p35 l=2
XMPINV st n vdd vdd sky130_fd_pr__pfet_01v8 W=1 L=1
XMNINV st n 0 0 sky130_fd_pr__nfet_01v8 W=20 L=1
Vstart p nst 0
XMST nst {start_gate} 0 0 sky130_fd_pr__nfet_01v8 W=1 L=1
Cn n 0 1p
{cp_line}
.control
set filetype=ascii
tran {tstep:.12g} {tstop:.12g}{uic_token}
wrdata results/data/{output}.dat v(vdd) v(n) v(p) v(s) v(st) i(Vleft) i(Vright) i(Vstart)
quit
.endc
.end
"""


def run_ngspice(tag):
    netlist = GENERATED / f"{tag}.cir"
    log = LOGS / f"{tag}.log"
    proc = subprocess.run(
        ["ngspice", "-b", str(netlist.relative_to(ROOT)), "-o", str(log.relative_to(ROOT))],
        cwd=ROOT,
        capture_output=True,
        text=True,
    )
    text = log.read_text(errors="replace") if log.exists() else ""
    fatal = re.search(r"(?im)^(?:ERROR:|Error:|.*fatal error)", text)
    if proc.returncode != 0 or fatal:
        raise RuntimeError(f"{tag}: ngspice rc={proc.returncode}; {fatal.group(0) if fatal else proc.stderr[-500:]}")
    return log


def read_wrdata(tag):
    rows = []
    for line in (DATA / f"{tag}.dat").read_text().splitlines():
        fields = line.split()
        if not fields:
            continue
        values = [float(value) for value in fields]
        if len(values) != 16:
            raise ValueError(f"{tag}: expected 16 columns, got {len(values)}")
        row = {"t": values[0]}
        for name, index in zip(("vdd", "n", "p", "s", "st", "ileft", "iright", "istart"), range(1, 16, 2)):
            row[name] = values[index]
        if not all(math.isfinite(value) for value in row.values()):
            raise ValueError(f"{tag}: non-finite sample")
        rows.append(row)
    if len(rows) < 20:
        raise ValueError(f"{tag}: only {len(rows)} samples")
    return rows


def median(values):
    return statistics.median(values)


def classify(vn, vst, ir, ist):
    if ir >= 1e-6 and vn >= 0.4 and vst <= 0.15:
        if ist <= 0.01 * ir:
            return "success"
        return "startup_residual"
    if ir < 100e-9 and vst > 1.5:
        return "zero_state"
    return "intermediate"


def extract_transient(tag, *, temp, startup, cp, kind, ramp, off_time, final_rise_start):
    rows = read_wrdata(tag)
    tstop = rows[-1]["t"]
    window = 20e-6
    tail = [row for row in rows if row["t"] >= tstop - window]
    vn = median([row["n"] for row in tail])
    vp = median([row["p"] for row in tail])
    vs = median([row["s"] for row in tail])
    vst = median([row["st"] for row in tail])
    ir_signed = median([row["iright"] for row in tail])
    ir = abs(ir_signed)
    il = median([row["ileft"] for row in tail])
    ist = abs(median([row["istart"] for row in tail]))
    status = classify(vn, vst, ir, ist)

    ready_at = None
    consecutive = 0
    for row in rows:
        if row["t"] < final_rise_start:
            continue
        core_ready = row["n"] >= 0.4 and row["st"] <= 0.15 and abs(row["iright"]) >= 1e-6
        consecutive = consecutive + 1 if core_ready else 0
        if consecutive >= 3:
            ready_at = row["t"]
            break
    ready_delay_us = None if ready_at is None else (ready_at - final_rise_start) * 1e6
    vdd_at_ready = None
    if ready_at is not None:
        nearest = min(rows, key=lambda row: abs(row["t"] - ready_at))
        vdd_at_ready = nearest["vdd"]
    injection_rows = [
        row for row in rows
        if row["t"] >= final_rise_start and (ready_at is None or row["t"] <= ready_at)
    ]
    ist_peak = max(abs(row["istart"]) for row in injection_rows)

    return {
        "tag": tag,
        "kind": kind,
        "temp_c": temp,
        "startup": "on" if startup else "off",
        "cp_pf": cp * 1e12,
        "ramp": ramp,
        "ramp_us": None if ramp is None else dict(RAMPS)[ramp] * 1e6,
        "off_us": None if off_time is None else off_time * 1e6,
        "samples": len(rows),
        "tstop_us": tstop * 1e6,
        "window_us": window * 1e6,
        "vdd": median([row["vdd"] for row in tail]),
        "v_n": vn,
        "v_p": vp,
        "v_s": vs,
        "v_st": vst,
        "i_right_uA": ir * 1e6,
        "i_right_signed_uA": ir_signed * 1e6,
        "i_left_uA": il * 1e6,
        "i_start_uA": ist * 1e6,
        "i_start_peak_uA": ist_peak * 1e6,
        "start_residual_pct": 100 * ist / ir if ir >= 1e-6 else None,
        "effective_r_kohm": vs / ir / 1e3 if ir > 1e-9 else None,
        "status": status,
        "ready_delay_us": ready_delay_us,
        "vdd_at_ready": vdd_at_ready,
    }


def run_transient(tag, *, kind, ramp_name, off_time, final_rise_start, **kwargs):
    netlist = circuit(output=tag, **kwargs)
    (GENERATED / f"{tag}.cir").write_text(netlist)
    log = run_ngspice(tag)
    result = extract_transient(
        tag,
        temp=kwargs["temp"],
        startup=kwargs["startup"],
        cp=kwargs["cp"],
        kind=kind,
        ramp=ramp_name,
        off_time=off_time,
        final_rise_start=final_rise_start,
    )
    result["log"] = str(log.relative_to(ROOT))
    print(
        f"{tag:38s} {result['status']:16s} "
        f"In={result['i_right_uA']:10.5f} uA Vn={result['v_n']:.5f} V "
        f"Vst={result['v_st']:.4f} V Ist={result['i_start_uA']:.3e} uA",
        flush=True,
    )
    return result


def run_operating_point(temp):
    tag = f"op_{temp:+d}c".replace("+", "p").replace("-", "m")
    netlist = circuit(
        temp=temp,
        vdd="1.8",
        startup=True,
        cp=0,
        tstop=100e-6,
        tstep=0.1e-6,
        output=tag,
    )
    # Replace the transient control block with an operating-point print block.
    netlist = re.sub(
        r"\.control\n.*?\n\.endc",
        """.control
op
print v(n) v(p) v(s) v(st) i(Vleft) i(Vright) i(Vstart)
quit
.endc""",
        netlist,
        flags=re.S,
    )
    (GENERATED / f"{tag}.cir").write_text(netlist)
    log = run_ngspice(tag)
    text = log.read_text(errors="replace")

    def number(name):
        match = re.search(rf"(?im)^{re.escape(name)}\s*=\s*([-+0-9.eE]+)", text)
        if not match:
            raise ValueError(f"{tag}: missing {name}")
        return float(match.group(1))

    result = {
        "tag": tag,
        "temp_c": temp,
        "v_n": number("v(n)"),
        "v_p": number("v(p)"),
        "v_s": number("v(s)"),
        "v_st": number("v(st)"),
        "i_left_uA": number("i(vleft)") * 1e6,
        "i_right_uA": number("i(vright)") * 1e6,
        "i_start_uA": number("i(vstart)") * 1e6,
    }
    result["effective_r_kohm"] = result["v_s"] / (result["i_right_uA"] * 1e-6) / 1e3
    print(
        f"{tag:38s} op               In={result['i_right_uA']:10.5f} uA "
        f"Vn={result['v_n']:.5f} V Vst={result['v_st']:.5f} V",
        flush=True,
    )
    return result


def main():
    cases = []
    for temp in TEMPERATURES:
        for ramp_name, rise in RAMPS:
            tstop = rise + 100e-6
            tstep = min(rise / 500, 0.2e-6)
            for startup in (True, False):
                tag = f"ramp_{ramp_name}_{temp:+d}c_{'on' if startup else 'off'}".replace("+", "p").replace("-", "m")
                vdd = f"PWL(0 0 {rise:.12g} 1.8 {tstop:.12g} 1.8)"
                cases.append(dict(
                    tag=tag, temp=temp, vdd=vdd, startup=startup, cp=0,
                    tstop=tstop, tstep=tstep, kind="ramp", ramp_name=ramp_name,
                ))

    for cp in (0.05e-12, 0.1e-12, 1e-12):
        for ramp_name, rise in RAMPS:
            tstop = rise + 100e-6
            tstep = min(rise / 500, 0.2e-6)
            cp_tag = f"{cp * 1e12:g}p".replace(".", "p")
            tag = f"coupling_{ramp_name}_27c_cp{cp_tag}_off"
            vdd = f"PWL(0 0 {rise:.12g} 1.8 {tstop:.12g} 1.8)"
            cases.append(dict(
                tag=tag, temp=27, vdd=vdd, startup=False, cp=cp,
                tstop=tstop, tstep=tstep, kind="coupling", ramp_name=ramp_name,
            ))

    for startup in (True, False):
        tag = f"ic_zero_full_supply_27c_{'on' if startup else 'off'}"
        cases.append(dict(
            tag=tag, temp=27, vdd="1.8", startup=startup, cp=0,
            ic="v(n)=0 v(p)=1.8 v(st)=1.8", uic=True,
            tstop=100e-6, tstep=0.05e-6, kind="initial_condition", ramp_name=None,
        ))

    for off_time in (1e-6, 100e-6, 1e-3):
        for startup in (True, False):
            rise = 1.8e-6
            fall_start = 20e-6
            rise_start = 21e-6 + off_time
            tstop = rise_start + rise + 100e-6
            off_tag = f"{off_time * 1e6:g}us".replace(".", "p")
            tag = f"restart_off{off_tag}_27c_{'on' if startup else 'off'}"
            vdd = (
                f"PWL(0 1.8 {fall_start:.12g} 1.8 21e-6 0 "
                f"{rise_start:.12g} 0 {rise_start + rise:.12g} 1.8 {tstop:.12g} 1.8)"
            )
            cases.append(dict(
                tag=tag, temp=27, vdd=vdd, startup=startup, cp=0,
                tstop=tstop, tstep=0.05e-6, kind="restart", ramp_name="fast",
                off_time=off_time, final_rise_start=rise_start,
            ))

    ops = [run_operating_point(temp) for temp in TEMPERATURES]
    records = []
    for original in cases:
        case = dict(original)
        records.append(run_transient(
            case.pop("tag"),
            kind=case.pop("kind"),
            ramp_name=case.pop("ramp_name", None),
            off_time=case.pop("off_time", None),
            final_rise_start=case.pop("final_rise_start", 0.0),
            **case,
        ))

    fields = list(records[0])
    with (RESULTS / "transient_matrix.csv").open("w", newline="") as handle:
        writer = csv.DictWriter(handle, fieldnames=fields, lineterminator="\n")
        writer.writeheader()
        writer.writerows(records)

    summary = {
        "date": date.today().isoformat(),
        "simulator": "ngspice-42",
        "environment": "Ubuntu 24.04.5",
        "skywater_pdk_commit": "7198cf647113f56041e02abf3eb623692820c5e1",
        "model_include_root": str(MODEL_ROOT),
        "model": "sky130_fd_pr latest, TT corner plus typical r+c models",
        "supply_v": 1.8,
        "success_rule": "tail median |Iright| >= 1 uA, Vn >= 0.4 V, Vst <= 0.15 V, and |Istart| <= 1% of |Iright|",
        "zero_rule": "tail median |Iright| < 100 nA and Vst > 1.5 V; all remaining cases are intermediate",
        "tail_window": "last 20 us of each run; all waveforms include at least 100 us after the final supply ramp",
        "operating_points": ops,
        "cases": records,
    }
    (RESULTS / "summary.json").write_text(json.dumps(summary, indent=2, ensure_ascii=False) + "\n")

    counts = {}
    for record in records:
        counts[record["status"]] = counts.get(record["status"], 0) + 1
    print(f"\n{len(ops)} operating points; {len(records)} transient cases: {counts}")
    print(f"Wrote {RESULTS / 'transient_matrix.csv'} and {RESULTS / 'summary.json'}")


if __name__ == "__main__":
    main()
