#!/usr/bin/env python3
"""Voltage-divider BJT bias: analytic estimates and ngspice DC work points.

Standard library only.  The transistor is an explicit teaching model, not a
specific manufacturer part.  All currents are reported in mA and powers in mW
unless a column name says otherwise.
"""

from __future__ import annotations

import csv
import json
import os
import shutil
import subprocess
from itertools import product
from pathlib import Path

ROOT = Path(__file__).resolve().parent
RESULTS = ROOT / "results"

VCC = 12.0
R1_NOM = 39_000.0
R2_NOM = 10_000.0
RC_NOM = 2_000.0
RE_NOM = 1_000.0
TOL = 0.05
VBE_HAND = 0.70
BETAS = (100, 200, 300)

MODEL = "IS=1e-15 NF=1 VAF=80 RB=10 RC=1"
SOLVER = ".options reltol=1e-6 abstol=1e-14 vntol=1e-9"


def find_ngspice() -> str:
    candidate = os.environ.get("NGSPICE")
    if candidate:
        return candidate
    found = shutil.which("ngspice")
    if found:
        return found
    fallback = "/usr/local/bin/ngspice"
    if Path(fallback).exists():
        return fallback
    raise RuntimeError("ngspice not found; set NGSPICE to the ngspice-47 executable")


def write_csv(name: str, rows: list[dict], fields: list[str] | None = None) -> None:
    if not rows:
        raise ValueError(f"no rows for {name}")
    fields = fields or list(rows[0])
    with (RESULTS / name).open("w", newline="", encoding="utf-8") as handle:
        writer = csv.DictWriter(handle, fieldnames=fields, extrasaction="ignore")
        writer.writeheader()
        writer.writerows(rows)


def resistor_cases() -> list[dict]:
    """Nominal plus all 16 independent +/-5% corners for the stiff divider."""
    cases = [
        {
            "case": "nom", "k": 1.0, "corner": "nom",
            "r1": R1_NOM, "r2": R2_NOM, "rc": RC_NOM, "re": RE_NOM,
        }
    ]
    signs = (-1, 1)
    for s1, s2, sc, se in product(signs, repeat=4):
        cases.append(
            {
                "case": f"r1{s1:+d}_r2{s2:+d}_rc{sc:+d}_re{se:+d}",
                "k": 1.0,
                "corner": f"R1{s1 * 5:+d}% R2{s2 * 5:+d}% RC{sc * 5:+d}% RE{se * 5:+d}%",
                "r1": R1_NOM * (1 + s1 * TOL),
                "r2": R2_NOM * (1 + s2 * TOL),
                "rc": RC_NOM * (1 + sc * TOL),
                "re": RE_NOM * (1 + se * TOL),
            }
        )
    # The 10x divider has the same unloaded Vth but 10x Thevenin resistance.
    cases.append(
        {
            "case": "weak_nom", "k": 10.0, "corner": "weak nominal",
            "r1": R1_NOM * 10, "r2": R2_NOM * 10,
            "rc": RC_NOM, "re": RE_NOM,
        }
    )
    return cases


def run_workpoints() -> list[dict]:
    cases = resistor_cases()
    jobs: list[tuple[dict, int]] = []
    for case in cases:
        for bf in BETAS:
            jobs.append((case, bf))

    lines = [
        "* Voltage-divider BJT bias: nominal, tolerance and weak-divider cases",
        "* Teaching NPN model; no specific device or measured hardware claim.",
        SOLVER,
        ".param BFVAL=200",
        "VCC vcc 0 DC 12",
        "R1 vcc b 39k",
        "R2 b 0 10k",
        "RC vcc c 2k",
        "RE e 0 1k",
        "Q1 c b e NBJT",
        f".model NBJT NPN(BF={{BFVAL}} {MODEL})",
        ".control",
        "set noaskquit",
    ]
    for case, bf in jobs:
        lines.extend(
            [
                f"alterparam BFVAL={bf}",
                "reset",
                f"alter R1 = {case['r1']:.10g}",
                f"alter R2 = {case['r2']:.10g}",
                f"alter RC = {case['rc']:.10g}",
                f"alter RE = {case['re']:.10g}",
                "op",
                (
                    "echo \"DATA "
                    f"{case['case']} {case['k']:.0f} {bf} "
                    f"{case['r1']:.10g} {case['r2']:.10g} "
                    f"{case['rc']:.10g} {case['re']:.10g} "
                    "$&v(b) $&v(e) $&v(c) $&@q1[ib] $&@q1[ic] $&@q1[vbe] $&@q1[vbc]"
                    "\""
                ),
            ]
        )
    lines.extend(["quit", ".endc", ".end", ""])
    netlist = RESULTS / "workpoints.cir"
    netlist.write_text("\n".join(lines), encoding="utf-8")

    proc = subprocess.run(
        [find_ngspice(), "-b", str(netlist)],
        capture_output=True,
        text=True,
        check=False,
    )
    output = proc.stdout + proc.stderr
    (RESULTS / "workpoints_ngspice.log").write_text(output, encoding="utf-8")
    if proc.returncode != 0:
        raise RuntimeError(f"ngspice failed ({proc.returncode}); see results/workpoints_ngspice.log")

    rows: list[dict] = []
    for line in output.splitlines():
        if not line.startswith("DATA "):
            continue
        fields = line.split()
        if len(fields) != 15:
            raise RuntimeError(f"unexpected DATA row: {line}")
        (
            _, case, k, bf, r1, r2, rc, re,
            vb, ve, vc, ib, ic, vbe, vbc,
        ) = fields
        vals = {
            "k": float(k), "bf": int(bf),
            "r1_ohm": float(r1), "r2_ohm": float(r2),
            "rc_ohm": float(rc), "re_ohm": float(re),
            "vb_V": float(vb), "ve_V": float(ve), "vc_V": float(vc),
            "ib_A": float(ib), "ic_A": float(ic),
            "vbe_V": float(vbe), "vbc_V": float(vbc),
        }
        derive(vals)
        vals["case"] = case
        vals["corner"] = next(c["corner"] for c in cases if c["case"] == case)
        rows.append(vals)

    if len(rows) != len(jobs):
        raise RuntimeError(f"expected {len(jobs)} DATA rows, got {len(rows)}")

    for row in rows:
        if row["vbc_V"] >= 0 or row["vce_V"] <= 0.3:
            raise AssertionError(f"not in forward-active region: {row['case']} BF={row['bf']}")
        kcl = row["i1_mA"] - row["i2_mA"] - row["ib_uA"] / 1000.0
        if abs(kcl) > 0.002:
            raise AssertionError(f"base-node KCL mismatch {kcl} mA: {row}")
    return rows


def derive(row: dict) -> None:
    vb, ve, vc = row["vb_V"], row["ve_V"], row["vc_V"]
    ib, ic = row["ib_A"], row["ic_A"]
    r1, r2, rc, re = row["r1_ohm"], row["r2_ohm"], row["rc_ohm"], row["re_ohm"]
    row.update(
        {
            "ib_uA": ib * 1e6,
            "ic_mA": ic * 1e3,
            "ie_mA": ve / re * 1e3,
            "vce_V": vc - ve,
            "hfe_dc": ic / ib,
            "i1_mA": (VCC - vb) / r1 * 1e3,
            "i2_mA": vb / r2 * 1e3,
            "irc_mA": (VCC - vc) / rc * 1e3,
            "pq_mW": ((vc - ve) * ic + row["vbe_V"] * ib) * 1e3,
            "pr1_mW": (VCC - vb) ** 2 / r1 * 1e3,
            "pr2_mW": vb**2 / r2 * 1e3,
            "prc_mW": (VCC - vc) ** 2 / rc * 1e3,
            "pre_mW": ve**2 / re * 1e3,
        }
    )


def hand_estimates(row: dict) -> dict:
    r1, r2, re, rc = row["r1_ohm"], row["r2_ohm"], row["re_ohm"], row["rc_ohm"]
    bf = row["bf"]
    vth = VCC * r2 / (r1 + r2)
    rth = r1 * r2 / (r1 + r2)

    # Stiff-divider estimate: Ib*Rth is ignored and Ic is approximately Ie.
    ve_stiff = vth - VBE_HAND
    ie_stiff = ve_stiff / re
    ic_stiff = ie_stiff
    vce_stiff = VCC - ic_stiff * rc - ie_stiff * re

    # Exact base-current loading, still ignoring Early effect and RB/RC.
    ib_exact = (vth - VBE_HAND) / (rth + (bf + 1) * re)
    ic_exact = bf * ib_exact
    ie_exact = (bf + 1) * ib_exact
    ve_exact = ie_exact * re
    vc_exact = VCC - ic_exact * rc
    vce_exact = vc_exact - ve_exact

    return {
        "case": row["case"], "k": row["k"], "bf": bf,
        "vth_V": vth, "rth_kohm": rth / 1e3,
        "ib_sim_uA": row["ib_uA"], "ic_sim_mA": row["ic_mA"],
        "vbe_sim_V": row["vbe_V"], "vce_sim_V": row["vce_V"],
        "ic_stiff_mA": ic_stiff * 1e3,
        "stiff_error_pct": (ic_stiff / row["ic_A"] - 1) * 100,
        "vce_stiff_V": vce_stiff,
        "ib_exact_uA": ib_exact * 1e6,
        "ic_exact_mA": ic_exact * 1e3,
        "exact_error_pct": (ic_exact / row["ic_A"] - 1) * 100,
        "vce_exact_V": vce_exact,
    }


def run_beta_sweep() -> list[dict]:
    betas = list(range(50, 401, 25))
    lines = [
        "* Nominal resistors; BF sweep for 1x and 10x divider impedance",
        SOLVER,
        ".param BFVAL=50",
        "VCC vcc 0 DC 12",
        "R1 vcc b 39k",
        "R2 b 0 10k",
        "RC vcc c 2k",
        "RE e 0 1k",
        "Q1 c b e NBJT",
        f".model NBJT NPN(BF={{BFVAL}} {MODEL})",
        ".control",
        "set noaskquit",
    ]
    jobs = []
    for k in (1, 10):
        for bf in betas:
            jobs.append((k, bf))
            lines.extend(
                [
                    f"alterparam BFVAL={bf}",
                    "reset",
                    f"alter R1 = {R1_NOM * k:.10g}",
                    f"alter R2 = {R2_NOM * k:.10g}",
                    "alter RC = 2000",
                    "alter RE = 1000",
                    "op",
                    (
                        f"echo \"DATA {k:.0f} {bf} $&v(b) $&v(e) $&v(c) "
                        "$&@q1[ib] $&@q1[ic] $&@q1[vbe] $&@q1[vbc]\""
                    ),
                ]
            )
    lines.extend(["quit", ".endc", ".end", ""])
    netlist = RESULTS / "beta_sweep.cir"
    netlist.write_text("\n".join(lines), encoding="utf-8")
    proc = subprocess.run([find_ngspice(), "-b", str(netlist)], capture_output=True, text=True)
    output = proc.stdout + proc.stderr
    (RESULTS / "beta_sweep_ngspice.log").write_text(output, encoding="utf-8")
    if proc.returncode != 0:
        raise RuntimeError("ngspice beta sweep failed")

    rows = []
    for line in output.splitlines():
        if not line.startswith("DATA "):
            continue
        f = line.split()
        if len(f) != 10:
            raise RuntimeError(f"unexpected beta DATA row: {line}")
        k, bf, vb, ve, vc, ib, ic, vbe, vbc = f[1:]
        row = {
            "k": float(k), "bf": int(bf),
            "r1_ohm": R1_NOM * float(k), "r2_ohm": R2_NOM * float(k),
            "rc_ohm": RC_NOM, "re_ohm": RE_NOM,
            "vb_V": float(vb), "ve_V": float(ve), "vc_V": float(vc),
            "ib_A": float(ib), "ic_A": float(ic),
            "vbe_V": float(vbe), "vbc_V": float(vbc),
            "case": f"beta_k{k}", "corner": "nominal",
        }
        derive(row)
        rows.append(row)
    if len(rows) != len(jobs):
        raise RuntimeError(f"beta sweep expected {len(jobs)} rows, got {len(rows)}")
    write_csv("beta_sweep.csv", rows)
    return rows


def fmt_row(row: dict) -> str:
    return (
        f"k={row['k']:<2.0f} BF={row['bf']:<3d} "
        f"Ib={row['ib_uA']:7.3f} uA Ic={row['ic_mA']:7.4f} mA "
        f"hFE={row['hfe_dc']:6.1f} Vbe={row['vbe_V']:.4f} V "
        f"Vb={row['vb_V']:.4f} Ve={row['ve_V']:.4f} Vc={row['vc_V']:.4f} "
        f"Vce={row['vce_V']:.4f} V Pq={row['pq_mW']:.3f} mW"
    )


def main() -> None:
    RESULTS.mkdir(exist_ok=True)
    print("BJT divider bias | ngspice DC operating points")
    print(f"VCC={VCC:g} V; nominal R1/R2/RC/RE=39k/10k/2k/1k; resistor tolerance=+/-5%")
    print(f"Teaching NPN: IS=1e-15, NF=1, VAF=80, RB=10, RC=1; T=27 C; hand Vbe={VBE_HAND:.2f} V")
    print("Active-region check: Vbc<0 and Vce>0.3 V for every reported point")

    rows = run_workpoints()
    sweep = run_beta_sweep()

    nominal = [r for r in rows if r["case"] in ("nom", "weak_nom")]
    fields = list(nominal[0])
    write_csv("nominal_workpoints.csv", nominal, fields)
    write_csv("all_workpoints.csv", rows, fields)
    hand = [hand_estimates(r) for r in nominal]
    write_csv("hand_estimates.csv", hand)

    print("\n== nominal resistor values, beta comparison ==")
    for row in nominal:
        print(fmt_row(row))

    print("\n== base-current loading and hand estimates ==")
    print("k  BF  Vth(V) Rth(k) | Ic sim(mA) stiff(mA) err(%) exact(mA) err(%) | Vce sim/stiff/exact(V)")
    for h in hand:
        print(
            f"{h['k']:<2.0f} {h['bf']:<3d} {h['vth_V']:.4f} {h['rth_kohm']:7.3f} | "
            f"{h['ic_sim_mA']:8.4f} {h['ic_stiff_mA']:10.4f} {h['stiff_error_pct']:+8.2f} "
            f"{h['ic_exact_mA']:10.4f} {h['exact_error_pct']:+8.2f} | "
            f"{h['vce_sim_V']:.4f} {h['vce_stiff_V']:.4f} {h['vce_exact_V']:.4f}"
        )

    tolerance = [r for r in rows if r["k"] == 1.0 and r["case"] != "nom"]
    print("\n== 16 independent R1/R2/RC/RE +/-5% corners at each BF ==")
    tolerance_summary = []
    for bf in BETAS:
        group = [r for r in tolerance if r["bf"] == bf]
        print(f"BF={bf}")
        for metric, label, scale in (
            ("ic_mA", "Ic", 1.0),
            ("vce_V", "Vce", 1.0),
            ("pq_mW", "Pq", 1.0),
        ):
            lo = min(group, key=lambda r: r[metric])
            hi = max(group, key=lambda r: r[metric])
            print(
                f"  {label:<3} min={lo[metric] * scale:8.4f} [{lo['corner']}] "
                f"max={hi[metric] * scale:8.4f} [{hi['corner']}]"
            )
            tolerance_summary.append(
                {
                    "bf": bf, "metric": metric,
                    "min": lo[metric], "min_corner": lo["corner"],
                    "max": hi[metric], "max_corner": hi["corner"],
                }
            )
    write_csv("tolerance_summary.csv", tolerance_summary)

    print("\n== nominal branch currents and resistor power, BF=200 ==")
    r = next(r for r in nominal if r["k"] == 1.0 and r["bf"] == 200)
    print(
        f"R1: I={r['i1_mA']:.4f} mA P={r['pr1_mW']:.4f} mW; "
        f"R2: I={r['i2_mA']:.4f} mA P={r['pr2_mW']:.4f} mW"
    )
    print(
        f"RC: I={r['irc_mA']:.4f} mA P={r['prc_mW']:.4f} mW; "
        f"RE: I={r['ie_mA']:.4f} mA P={r['pre_mW']:.4f} mW; "
        f"Q1: P={r['pq_mW']:.4f} mW"
    )
    print(f"KCL at base: I1 = I2 + Ib (checked numerically for all {len(rows)} workpoints)")

    metrics = {
        "ngspice": "47",
        "temperature_C": 27,
        "model": {"type": "explicit teaching NPN", "parameters": MODEL},
        "vcc_V": VCC,
        "nominal": nominal,
        "hand_estimates": hand,
        "tolerance_summary": tolerance_summary,
        "checks": {"workpoint_rows": len(rows), "beta_sweep_rows": len(sweep), "all_active": True, "base_kcl_max_mA": 0.002},
    }
    (RESULTS / "metrics.json").write_text(
        json.dumps(metrics, ensure_ascii=False, indent=2), encoding="utf-8"
    )
    print(f"\nWrote {len(rows)} workpoints and {len(sweep)} beta-sweep rows to {RESULTS.name}/")


if __name__ == "__main__":
    main()
