#!/usr/bin/env python3
"""Measure resistor TC, MOS Vgs drift and closed-loop current drift in Sky130.

Only Python's standard library is used. ngspice-42 and the fixed Sky130 PDK
source tree are required. The zero-TC resistor is a renamed copy of the PDK
xhigh resistor subcircuit with only its rbody tc1/tc2 instance values zeroed.
"""

from __future__ import annotations

import csv
import difflib
import hashlib
import json
import math
import os
import re
import subprocess
from datetime import datetime
from pathlib import Path

ROOT = Path(__file__).resolve().parent
RESULTS = ROOT / "results"
DATA = RESULTS / "data"
LOGS = RESULTS / "logs"
GENERATED = RESULTS / "generated"
for directory in (RESULTS, DATA, LOGS, GENERATED):
    directory.mkdir(parents=True, exist_ok=True)

EXPECTED_COMMIT = "7198cf647113f56041e02abf3eb623692820c5e1"
EXPECTED_SOURCE_SHA256 = {
    "base": "b757b1ff2e14fe28d3380a173b29235b7db5ec12a7298c55dc87a7807d07e884",
    "wrapper": "940ed59e4935e9f8bda6fe493bf0e5a33f7d7a6961f73fdb15e666637fa50f83",
}
PDK_ROOT = Path(os.environ.get("SKYWATER_PDK_ROOT", "/opt/skywater-pdk")).expanduser()
MODEL_ROOT = PDK_ROOT / "libraries/sky130_fd_pr/latest"
MOSFET_N = "sky130_fd_pr__nfet_01v8"
MOSFET_P = "sky130_fd_pr__pfet_01v8"
INTERNAL_N = "msky130_fd_pr__nfet_01v8"
INTERNAL_P = "msky130_fd_pr__pfet_01v8"
RESISTOR = "sky130_fd_pr__res_xhigh_po_0p35"
ZERO_RESISTOR = RESISTOR + "_zero"
RESISTOR_W_UM = 0.35
RESISTOR_L_UM = 2.0
RESISTOR_COUNT = 1
VDD = 1.8
TEMPERATURES_C = (-40, 0, 27, 85, 125)
SWEEP_MIN_C = -40
SWEEP_MAX_C = 125
SWEEP_STEP_C = 1
RESISTOR_TEST_V = 0.1
NORMAL_NODESET = "v(n)=0.72 v(p)=0.71 v(s)=0.08"
ZERO_NODESET = "v(n)=0 v(p)=1.8 v(s)=0"

MODEL_INCLUDES = f"""
.include "{MODEL_ROOT / 'models/corners/tt.spice'}"
.include "{MODEL_ROOT / 'models/r+c/res_typical__cap_typical.spice'}"
.include "{MODEL_ROOT / 'models/r+c/res_typical__cap_typical__lin.spice'}"
""".strip()
OPTIONS = (
    ".options scale=1e-6 tnom=27 reltol=1e-8 abstol=1e-15 "
    "vntol=1e-8 itl1=500 itl2=200"
)


def run_command(command: list[str]) -> str:
    proc = subprocess.run(command, capture_output=True, text=True)
    return (proc.stdout or "") + (proc.stderr or "")


def environment() -> dict:
    ngspice = run_command(["ngspice", "--version"])
    match = re.search(r"ngspice-(\d+)", ngspice)
    if not match or match.group(1) != "42":
        raise SystemExit("ngspice-42 is required; refusing to mix simulator versions")
    os_release = {}
    path = Path("/etc/os-release")
    if path.exists():
        for line in path.read_text().splitlines():
            if "=" in line:
                key, value = line.split("=", 1)
                os_release[key] = value.strip('"')
    lock_path = Path("/opt/eda-golden-analog.lock")
    lock_text = lock_path.read_text() if lock_path.exists() else ""
    actual_commit = None
    commit_source = "unverified"
    if lock_text:
        if EXPECTED_COMMIT not in lock_text:
            raise SystemExit(f"Expected PDK commit {EXPECTED_COMMIT} absent from model lock")
        actual_commit = EXPECTED_COMMIT
        commit_source = "environment lock"
    else:
        git_commit = subprocess.run(
            ["git", "-C", str(PDK_ROOT), "rev-parse", "HEAD"],
            capture_output=True,
            text=True,
        )
        candidate = git_commit.stdout.strip()
        if git_commit.returncode == 0 and re.fullmatch(r"[0-9a-f]{40}", candidate):
            if candidate != EXPECTED_COMMIT:
                raise SystemExit(
                    f"PDK HEAD is {candidate}; expected {EXPECTED_COMMIT}. "
                    "Check out the documented commit or set SKYWATER_PDK_ROOT to a matching tree."
                )
            actual_commit = candidate
            commit_source = "git HEAD"
    now = datetime.now().astimezone()
    return {
        "date": now.date().isoformat(),
        "timestamp_with_timezone": now.isoformat(),
        "simulator": match.group(0),
        "ngspice_version_output": ngspice.splitlines()[:8],
        "os": os_release,
        "skywater_pdk_commit": actual_commit,
        "expected_skywater_pdk_commit": EXPECTED_COMMIT,
        "pdk_commit_verified": actual_commit == EXPECTED_COMMIT,
        "pdk_commit_source": commit_source,
        "pdk_lock": lock_text,
        "model_root": str(MODEL_ROOT),
        "model_corner": "TT plus typical r+c and linear r+c models",
        "tnom_c": 27,
        "temperature_sweep_c": [SWEEP_MIN_C, SWEEP_MAX_C, SWEEP_STEP_C],
        "detail_temperatures_c": list(TEMPERATURES_C),
    }


def make_zero_tc_model() -> dict:
    base_path = MODEL_ROOT / "cells/res_xhigh_po/sky130_fd_pr__res_xhigh_po__base.model.spice"
    wrapper_path = MODEL_ROOT / "cells/res_xhigh_po/sky130_fd_pr__res_xhigh_po_0p35.model.spice"
    base_bytes = base_path.read_bytes()
    wrapper_bytes = wrapper_path.read_bytes()
    for name, data in (("base", base_bytes), ("wrapper", wrapper_bytes)):
        digest = hashlib.sha256(data).hexdigest()
        if digest != EXPECTED_SOURCE_SHA256[name]:
            raise SystemExit(
                f"Unexpected {name} resistor model SHA-256 {digest}; "
                f"expected {EXPECTED_SOURCE_SHA256[name]}. Refusing to modify an unknown PDK source."
            )
    base = base_bytes.decode()
    wrapper = wrapper_bytes.decode()
    original_tc1 = re.search(r"^\+ tc1\s*=\s*([^\s]+)", base, re.M)
    original_tc2 = re.search(r"^\+ tc2\s*=\s*([^\s]+)", base, re.M)
    if not original_tc1 or not original_tc2:
        raise SystemExit("Could not identify xhigh rbody tc1/tc2 lines")
    if base.count("+ tc1 = -1.47e-3") != 1 or base.count("+ tc2 = 2.7e-6") != 1:
        raise SystemExit("Unexpected xhigh temperature-coefficient source text")

    zero_base = base.replace("sky130_fd_pr__res_xhigh_po__base", "sky130_fd_pr__res_xhigh_po__base_zero")
    zero_base = zero_base.replace("+ tc1 = -1.47e-3", "+ tc1 = 0.0")
    zero_base = zero_base.replace("+ tc2 = 2.7e-6", "+ tc2 = 0.0")
    zero_wrapper = wrapper.replace(RESISTOR, ZERO_RESISTOR)
    zero_wrapper = zero_wrapper.replace(
        "sky130_fd_pr__res_xhigh_po__base", "sky130_fd_pr__res_xhigh_po__base_zero"
    )
    text = (
        "* Renamed Sky130 xhigh resistor copy; only rbody tc1/tc2 are zeroed.\n"
        "* Source files are retained below under their original SkyWater license.\n\n"
        + zero_wrapper
        + "\n\n"
        + zero_base
    )
    (RESULTS / "zero-tc-models.spice").write_text(text)
    diff = "".join(
        difflib.unified_diff(
            (wrapper + "\n" + base).splitlines(True),
            (zero_wrapper + "\n" + zero_base).splitlines(True),
            fromfile="PDK original wrapper+base",
            tofile="zero-TC wrapper+base",
        )
    )
    (RESULTS / "zero-tc-model.diff").write_text(diff)
    return {
        "base_source": str(base_path),
        "wrapper_source": str(wrapper_path),
        "base_sha256": hashlib.sha256(base_bytes).hexdigest(),
        "wrapper_sha256": hashlib.sha256(wrapper_bytes).hexdigest(),
        "rbody_tc1_original": original_tc1.group(1),
        "rbody_tc2_original": original_tc2.group(1),
        "rbody_tc1_zero": 0.0,
        "rbody_tc2_zero": 0.0,
        "tnom_source_line": "*+tnom = 30.0 (commented in PDK; deck explicitly sets tnom=27)",
        "note": "Only rbody temperature coefficients changed; contacts, voltage coefficients, dimensions and parasitics are unchanged.",
    }


def deck_header(title: str, *, zero_tc: bool = False) -> str:
    zero_include = (
        f'.include "{RESULTS / "zero-tc-models.spice"}"\n' if zero_tc else ""
    )
    return f"""* {title}
* Sky130 TT; scale=1e-6 means W/L and resistor length are in micrometres.
{MODEL_INCLUDES}
{zero_include}{OPTIONS}
"""


def run_ngspice(tag: str, netlist: str) -> str:
    cir = GENERATED / f"{tag}.cir"
    log = LOGS / f"{tag}.log"
    cir.write_text(netlist)
    proc = subprocess.run(
        ["ngspice", "-b", str(cir.relative_to(ROOT)), "-o", str(log.relative_to(ROOT))],
        cwd=ROOT,
        capture_output=True,
        text=True,
    )
    text = log.read_text(errors="replace") if log.exists() else ""
    fatal = re.search(r"(?im)^(?:Error:|Fatal error:|.*fatal error|.*simulation aborted)", text)
    if proc.returncode != 0 or fatal or "ngspice-42 done" not in text:
        tail = "\n".join(text.splitlines()[-30:])
        raise RuntimeError(f"{tag}: ngspice failed rc={proc.returncode}\n{tail}\n{proc.stderr[-500:]}")
    return text


def parse_scalars(text: str) -> dict[str, float]:
    values: dict[str, float] = {}
    number = r"[-+]?(?:\d+\.\d*|\.\d+|\d+)(?:[eE][-+]?\d+)?"
    for line in text.splitlines():
        match = re.match(rf"^\s*(\S+)\s*=\s*({number})\s*$", line)
        if match:
            values[match.group(1).lower()] = float(match.group(2))
    return values


def read_wrdata(tag: str, vector_count: int) -> list[list[float]]:
    path = DATA / f"{tag}.dat"
    rows = []
    expected = vector_count * 2
    for line in path.read_text().splitlines():
        fields = line.split()
        if not fields:
            continue
        values = [float(field) for field in fields]
        if len(values) != expected:
            raise ValueError(f"{tag}: expected {expected} columns, got {len(values)}")
        if not all(math.isfinite(value) for value in values):
            raise ValueError(f"{tag}: non-finite value")
        rows.append(values)
    if len(rows) != SWEEP_MAX_C - SWEEP_MIN_C + 1:
        raise ValueError(f"{tag}: expected 166 temperature points, got {len(rows)}")
    return rows


def resistor_sweep(variant: str) -> list[dict]:
    zero = variant == "zero_tc"
    device = ZERO_RESISTOR if zero else RESISTOR
    tag = f"resistor-r-temperature-{variant}"
    netlist = deck_header(f"Independent resistor R(T), {variant}", zero_tc=zero) + f"""
Vtest r 0 {RESISTOR_TEST_V:g}
XR r 0 0 {device} w={RESISTOR_W_UM:g} l={RESISTOR_L_UM:g}
.control
set filetype=ascii
set numdgt=12
dc temp {SWEEP_MIN_C} {SWEEP_MAX_C} {SWEEP_STEP_C}
wrdata results/data/{tag}.dat v(r) i(Vtest)
quit
.endc
.end
"""
    text = run_ngspice(tag, netlist)
    rows = read_wrdata(tag, 2)
    result = []
    for row in rows:
        temp, voltage, temp_again, current = row
        if abs(temp - temp_again) > 1e-9 or abs(voltage - RESISTOR_TEST_V) > 1e-9:
            raise ValueError(f"{tag}: inconsistent sweep row")
        resistance = voltage / abs(current)
        result.append({
            "variant": variant,
            "temp_c": temp,
            "voltage_v": voltage,
            "current_uA": abs(current) * 1e6,
            "resistance_ohm": resistance,
        })
    r27 = next(row["resistance_ohm"] for row in result if row["temp_c"] == 27)
    for row in result:
        row["normalized_r27"] = row["resistance_ohm"] / r27
    print(
        f"RES {variant:8s} R27={r27:.6f} ohm "
        f"R-40={result[0]['resistance_ohm']:.6f} R125={result[-1]['resistance_ohm']:.6f}",
        flush=True,
    )
    return result


def core_devices() -> str:
    return f"""
XMPL nl p vdd vdd {MOSFET_P} W=20 L=1
XMPR p p vdd vdd {MOSFET_P} W=20 L=1
XMNL n n 0 0 {MOSFET_N} W=4 L=2
XMNR ndr n s 0 {MOSFET_N} W=16 L=2
"""


def main_deck(*, zero_tc: bool, temperature: float | None = None, zero_guess: bool = False) -> str:
    device = ZERO_RESISTOR if zero_tc else RESISTOR
    temp_line = f".temp {temperature:g}" if temperature is not None else ""
    nodeset = ZERO_NODESET if zero_guess else NORMAL_NODESET
    return deck_header(
        f"Beta-multiplier core {'zero-TC' if zero_tc else 'full-TC'} "
        f"{'zero guess' if zero_guess else 'normal guess'}",
        zero_tc=zero_tc,
    ) + f"""
{temp_line}
.nodeset {nodeset}
Vdd vdd 0 {VDD:g}
Vleft n nl 0
Vright p ndr 0
{core_devices()}
XR s 0 0 {device} w={RESISTOR_W_UM:g} l={RESISTOR_L_UM:g}
"""


def dense_loop(variant: str) -> list[dict]:
    zero = variant == "zero_tc"
    tag = f"loop-i-temperature-{variant}"
    netlist = main_deck(zero_tc=zero) + f"""
.control
set filetype=ascii
set numdgt=12
dc temp {SWEEP_MIN_C} {SWEEP_MAX_C} {SWEEP_STEP_C}
wrdata results/data/{tag}.dat i(Vright) v(n) v(p) v(s)
quit
.endc
.end
"""
    text = run_ngspice(tag, netlist)
    rows = read_wrdata(tag, 4)
    result = []
    for row in rows:
        temp, signed_i, temp_n, vn, temp_p, vp, temp_s, vs = row
        if max(abs(temp - x) for x in (temp_n, temp_p, temp_s)) > 1e-9:
            raise ValueError(f"{tag}: misaligned vectors")
        current = abs(signed_i)
        result.append({
            "variant": variant,
            "temp_c": temp,
            "i_right_uA": current * 1e6,
            "v_n": vn,
            "v_p": vp,
            "v_s": vs,
            "vgs_left": vn,
            "vgs_right": vn - vs,
            "delta_vgs": vs,
            "effective_r_ohm": vs / current if current > 1e-12 else None,
        })
    i27 = next(row["i_right_uA"] for row in result if row["temp_c"] == 27)
    for row in result:
        row["normalized_i27"] = row["i_right_uA"] / i27
    print(f"LOOP {variant:8s} I27={i27:.9f} uA", flush=True)
    return result


def operating_point(variant: str, temperature: int, *, zero_guess: bool = False) -> dict:
    zero = variant == "zero_tc"
    suffix = "zero" if zero_guess else "normal"
    tag = f"op-{variant}-{temperature:+d}c-{suffix}".replace("+", "p").replace("-", "m")
    instances = {
        "xmnl": INTERNAL_N,
        "xmnr": INTERNAL_N,
        "xmpl": INTERNAL_P,
        "xmpr": INTERNAL_P,
    }
    prints = ["print v(n) v(p) v(s) v(nl) v(ndr) v(vdd)", "print i(Vleft) i(Vright)"]
    for inst, internal in instances.items():
        for quantity in ("vds", "vdsat", "vgs", "id"):
            prints.append(f"print @m.{inst}.{internal}[{quantity}]")
    netlist = main_deck(zero_tc=zero, temperature=temperature, zero_guess=zero_guess) + f"""
.control
set numdgt=12
op
{chr(10).join(prints)}
quit
.endc
.end
"""
    text = run_ngspice(tag, netlist)
    values = parse_scalars(text)
    result = {
        "variant": variant,
        "temp_c": temperature,
        "initial_guess": suffix,
        "v_n": values["v(n)"],
        "v_p": values["v(p)"],
        "v_s": values["v(s)"],
        "v_nl": values["v(nl)"],
        "v_ndr": values["v(ndr)"],
        "i_left_uA": abs(values["i(vleft)"]) * 1e6,
        "i_right_uA": abs(values["i(vright)"]) * 1e6,
        "devices": {},
    }
    for inst, internal in instances.items():
        device = {}
        for quantity in ("vds", "vdsat", "vgs", "id"):
            key = f"@m.{inst}.{internal}[{quantity}]"
            if key not in values:
                raise ValueError(f"{tag}: missing {key}")
            device[quantity] = values[key]
        device["saturated_magnitude"] = abs(device["vds"]) >= abs(device["vdsat"])
        result["devices"][inst] = device
    result["all_saturated_magnitude"] = all(
        device["saturated_magnitude"] for device in result["devices"].values()
    )
    result["zero_like"] = result["i_right_uA"] < 0.1
    if not zero_guess and result["zero_like"]:
        raise RuntimeError(f"{tag}: normal initial guess converged to zero-current solution")
    if zero_guess and not result["zero_like"]:
        print(f"NOTE {tag}: zero guess did not remain in zero state", flush=True)
    print(
        f"OP {variant:8s} {temperature:+4d} C {suffix:6s} "
        f"I={result['i_right_uA']:12.7f} uA Vn={result['v_n']:.7f} "
        f"Vs={result['v_s']:.7f} sat={result['all_saturated_magnitude']}",
        flush=True,
    )
    return result


def forced_off_check(temperature: int) -> dict:
    """Clamp the zero-state terminal potentials and check MOS off currents.

    The clamps are measurement fixtures, not a self-consistent DC operating
    point and not a power-up transient. They show whether n=0, p=VDD, s=0
    leaves the four core transistors essentially off.
    """
    tag = f"forced-off-{temperature:+d}c".replace("+", "p").replace("-", "m")
    instances = {
        "xmnl": INTERNAL_N,
        "xmnr": INTERNAL_N,
        "xmpl": INTERNAL_P,
        "xmpr": INTERNAL_P,
    }
    prints = []
    for inst, internal in instances.items():
        prints.append(f"print @m.{inst}.{internal}[id]")
    netlist = deck_header(f"Forced zero-state terminal check at {temperature} C") + f"""
.temp {temperature}
Vdd vdd 0 {VDD:g}
Vn n 0 0
Vp p 0 {VDD:g}
Vs s 0 0
Vleft n nl 0
Vright p ndr 0
{core_devices()}
XR s 0 0 {RESISTOR} w={RESISTOR_W_UM:g} l={RESISTOR_L_UM:g}
.control
set numdgt=12
op
{chr(10).join(prints)}
quit
.endc
.end
"""
    text = run_ngspice(tag, netlist)
    values = parse_scalars(text)
    device_ids = {}
    for inst, internal in instances.items():
        key = f"@m.{inst}.{internal}[id]"
        if key not in values:
            raise ValueError(f"{tag}: missing {key}")
        device_ids[inst] = values[key]
    max_abs_id_uA = max(abs(value) for value in device_ids.values()) * 1e6
    print(
        f"OFF {temperature:+4d} C max |Id|={max_abs_id_uA:.9f} uA "
        f"at n=0 p={VDD:g} s=0",
        flush=True,
    )
    return {
        "temp_c": temperature,
        "forced_v_n": 0.0,
        "forced_v_p": VDD,
        "forced_v_s": 0.0,
        "device_id_A": device_ids,
        "max_abs_id_uA": max_abs_id_uA,
        "note": "Voltage-source fixture, not a self-consistent solution or startup transient.",
    }


def fixed_current_vgs(current_uA: float, vs16: float) -> list[dict]:
    # One deck per temperature keeps the repeated operating-point prints
    # unambiguous and gives each point its own raw ngspice log.
    rows = []
    for temp in TEMPERATURES_C:
        one = deck_header(f"Fixed-current Vgs at {temp} C") + f"""
.temp {temp}
Vsrc16 s16 0 {vs16:.12g}
Iin4 0 g4 {current_uA:.12g}u
Iin16 0 g16 {current_uA:.12g}u
XM4 g4 g4 0 0 {MOSFET_N} W=4 L=2
XM16 g16 g16 s16 0 {MOSFET_N} W=16 L=2
.control
set numdgt=12
op
print v(g4) v(g16)
print @m.xm4.{INTERNAL_N}[vds] @m.xm4.{INTERNAL_N}[vdsat]
print @m.xm16.{INTERNAL_N}[vds] @m.xm16.{INTERNAL_N}[vdsat]
quit
.endc
.end
"""
        text = run_ngspice(f"diode-vgs-{temp:+d}c".replace("+", "p").replace("-", "m"), one)
        values = parse_scalars(text)
        vg4, vg16 = values["v(g4)"], values["v(g16)"]
        vgs16 = vg16 - vs16
        rows.append({
            "temp_c": temp,
            "fixed_current_uA": current_uA,
            "vs16_v": vs16,
            "vgs4_v": vg4,
            "vgs16_v": vgs16,
            "delta_vgs_v": vg4 - vgs16,
        })
        print(
            f"VGS fixed I={current_uA:.6f} uA {temp:+4d} C "
            f"Vgs4={vg4:.7f} V Vgs16={vg16-vs16:.7f} V "
            f"dVgs={vg4-vgs16:.7f} V",
            flush=True,
        )
    return rows


def write_csv(path: Path, rows: list[dict]) -> None:
    if not rows:
        return
    fields: list[str] = []
    for row in rows:
        for key in row:
            if key not in fields and not isinstance(row[key], dict):
                fields.append(key)
    with path.open("w", newline="") as handle:
        writer = csv.DictWriter(handle, fieldnames=fields, extrasaction="ignore", lineterminator="\n")
        writer.writeheader()
        writer.writerows(rows)


def linear_slope(rows: list[dict], x: str, y: str) -> float:
    xs = [row[x] for row in rows]
    ys = [row[y] for row in rows]
    xm = sum(xs) / len(xs)
    ym = sum(ys) / len(ys)
    return sum((x - xm) * (y - ym) for x, y in zip(xs, ys)) / sum((x - xm) ** 2 for x in xs)


def main() -> None:
    env = environment()
    model = make_zero_tc_model()
    print(
        f"Expected PDK {EXPECTED_COMMIT}; commit verified={env['pdk_commit_verified']} "
        f"({env['pdk_commit_source']}); resistor source SHA-256 pinned; ngspice-42; tnom=27 C",
        flush=True,
    )
    print(f"xhigh W={RESISTOR_W_UM} L={RESISTOR_L_UM}; series count={RESISTOR_COUNT}; test V={RESISTOR_TEST_V} V", flush=True)

    resistor_rows = []
    for variant in ("full_tc", "zero_tc"):
        resistor_rows.extend(resistor_sweep(variant))
    write_csv(RESULTS / "resistor-r-t.csv", resistor_rows)

    loop_rows = []
    op_rows = []
    for variant in ("full_tc", "zero_tc"):
        loop_rows.extend(dense_loop(variant))
        for temp in TEMPERATURES_C:
            op_rows.append(operating_point(variant, temp))
    write_csv(RESULTS / "loop-i-t.csv", loop_rows)
    write_csv(RESULTS / "operating-points.csv", op_rows)

    off_rows = [forced_off_check(temp) for temp in TEMPERATURES_C]
    write_csv(RESULTS / "forced-off-zero-check.csv", [
        {"temp_c": row["temp_c"], "max_abs_id_uA": row["max_abs_id_uA"]}
        for row in off_rows
    ])

    full27 = next(row for row in loop_rows if row["variant"] == "full_tc" and row["temp_c"] == 27)
    vgs_rows = fixed_current_vgs(full27["i_right_uA"], full27["v_s"])
    write_csv(RESULTS / "fixed-current-vgs.csv", vgs_rows)

    metrics = {}
    for variant in ("full_tc", "zero_tc"):
        rows = [row for row in loop_rows if row["variant"] == variant]
        rrows = [row for row in resistor_rows if row["variant"] == variant]
        i27 = next(row["i_right_uA"] for row in rows if row["temp_c"] == 27)
        r27 = next(row["resistance_ohm"] for row in rrows if row["temp_c"] == 27)
        r26 = next(row["resistance_ohm"] for row in rrows if row["temp_c"] == 26)
        r28 = next(row["resistance_ohm"] for row in rrows if row["temp_c"] == 28)
        r_slope27 = (r28 - r26) / 2.0
        i26 = next(row["i_right_uA"] for row in rows if row["temp_c"] == 26)
        i28 = next(row["i_right_uA"] for row in rows if row["temp_c"] == 28)
        i_slope27 = (i28 - i26) / 2.0
        metrics[variant] = {
            "i27_uA": i27,
            "r27_ohm": r27,
            "r_slope27_ohm_per_c": r_slope27,
            "r_tc27_ppm_per_c": 1e6 * r_slope27 / r27,
            "i_slope27_uA_per_c": i_slope27,
            "i_tempco27_ppm_per_c": 1e6 * i_slope27 / i27,
            "i_at_temperature_uA": {
                str(int(row["temp_c"])): row["i_right_uA"]
                for row in rows if row["temp_c"] in TEMPERATURES_C
            },
            "i_normalized_to_27": {
                str(int(row["temp_c"])): row["normalized_i27"]
                for row in rows if row["temp_c"] in TEMPERATURES_C
            },
            "r_normalized_to_27": {
                str(int(row["temp_c"])): row["normalized_r27"]
                for row in rrows if row["temp_c"] in TEMPERATURES_C
            },
            "r_slope_ohm_per_c_minus40_125": linear_slope(rrows, "temp_c", "resistance_ohm"),
            "i_slope_uA_per_c_minus40_125": linear_slope(rows, "temp_c", "i_right_uA"),
        }

    normal_ops = [row for row in op_rows if row["initial_guess"] == "normal"]
    summary = {
        "environment": env,
        "resistor": {
            "model": RESISTOR,
            "zero_model": ZERO_RESISTOR,
            "w_um": RESISTOR_W_UM,
            "l_um": RESISTOR_L_UM,
            "series_count": RESISTOR_COUNT,
            "sheet_rbody_param_ohm_per_square": 2000.0,
            "includes": MODEL_INCLUDES,
            "zero_tc": model,
            "independent_test": f"{RESISTOR_TEST_V:g} V fixed across resistor; R=V/|I|",
        },
        "circuit": {
            "topology": "PMOS 20/1 mirror; NMOS 4/2 diode left; NMOS 16/2 right with source resistor",
            "supply_v": VDD,
            "startup_device": "none in DC core; zero-state terminal potentials checked with voltage-source clamps",
            "normal_nodeset": NORMAL_NODESET,
            "zero_state_fixture": "force n=0, p=1.8 V, s=0 and print all four MOS drain currents; not a startup transient",
            "saturation_rule": "abs(Vds)>=abs(Vdsat) for all four core transistors; model diagnostic, not a process guarantee",
        },
        "metrics": metrics,
        "fixed_current_vgs": {
            "current_uA": full27["i_right_uA"],
            "vs16_v": full27["v_s"],
            "rows": vgs_rows,
            "vgs4_slope_mV_per_c": 1000 * linear_slope(vgs_rows, "temp_c", "vgs4_v"),
            "vgs16_slope_mV_per_c": 1000 * linear_slope(vgs_rows, "temp_c", "vgs16_v"),
            "delta_vgs_slope_mV_per_c": 1000 * linear_slope(vgs_rows, "temp_c", "delta_vgs_v"),
        },
        "operating_points": op_rows,
        "forced_off_zero_check": off_rows,
        "all_normal_points_saturated": all(row["all_saturated_magnitude"] for row in normal_ops),
        "attribution_boundary": "Full-minus-zero differences include resistor TC plus loop re-biasing and MOS/body-effect changes; they are not strictly additive source percentages.",
    }
    (RESULTS / "summary.json").write_text(json.dumps(summary, indent=2, ensure_ascii=False) + "\n")
    environment_text = (
        f"date: {env['date']}\n"
        f"timestamp: {env['timestamp_with_timezone']}\n"
        f"simulator: {env['simulator']}\n"
        f"skywater_pdk_commit: {env['skywater_pdk_commit'] or 'unverified'}\n"
        f"expected_skywater_pdk_commit: {env['expected_skywater_pdk_commit']}\n"
        f"pdk_commit_verified: {env['pdk_commit_verified']} ({env['pdk_commit_source']})\n"
        f"resistor_model_sha256: {EXPECTED_SOURCE_SHA256}\n"
        f"model_root: {MODEL_ROOT}\n"
        f"corner: {env['model_corner']}\n"
        f"tnom: 27 C\n"
        f"temperature detail: {list(TEMPERATURES_C)} C; dense sweep {SWEEP_MIN_C}..{SWEEP_MAX_C} step {SWEEP_STEP_C} C\n"
        f"os: {env['os'].get('PRETTY_NAME', 'unknown')}\n\n"
        + "\n".join(env["ngspice_version_output"])
        + "\n\n" + env["pdk_lock"]
    )
    (RESULTS / "environment.txt").write_text(environment_text)
    print("\nKEY RESULTS")
    for variant, item in metrics.items():
        print(
            f"{variant:8s} I(-40/27/125)="
            f"{item['i_at_temperature_uA']['-40']:.6f}/"
            f"{item['i_at_temperature_uA']['27']:.6f}/"
            f"{item['i_at_temperature_uA']['125']:.6f} uA; "
            f"R27={item['r27_ohm']:.3f} ohm"
        )
    print(f"Normal points all saturated: {summary['all_normal_points_saturated']}")
    print("Forced-off max |Id| uA: " + ", ".join(
        f"{row['temp_c']}C={row['max_abs_id_uA']:.6g}" for row in off_rows
    ))
    print(f"Vgs slopes mV/C: M4={summary['fixed_current_vgs']['vgs4_slope_mV_per_c']:.5f}, "
          f"M16={summary['fixed_current_vgs']['vgs16_slope_mV_per_c']:.5f}, "
          f"delta={summary['fixed_current_vgs']['delta_vgs_slope_mV_per_c']:.5f}")
    print(f"Wrote {RESULTS / 'resistor-r-t.csv'}, loop-i-t.csv, operating-points.csv, summary.json")


if __name__ == "__main__":
    main()
