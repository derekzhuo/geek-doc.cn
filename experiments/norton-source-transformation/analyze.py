#!/usr/bin/env python3
"""Extract ngspice DC operating point from results/run.log and compare both source forms.

Vth = 2.5 V, Rth = Rn = 5 kohm, In = Vth / Rth = 500 uA.
Thevenin: ideal 2.5 V source + 5 kohm in series.
Norton:   ideal 500 uA source (GND -> node) + 5 kohm in parallel.
Only the standard library is used.
"""
import csv
import re
from pathlib import Path

HERE = Path(__file__).resolve().parent
LOG = HERE / "results" / "run.log"
OUT = HERE / "results" / "compare.csv"

VTH = 2.5
RTH = 5000.0
IN = VTH / RTH * 1e6  # uA
METER = 1e12

values = {}
for line in LOG.read_text(encoding="utf-8").splitlines():
    m = re.match(r"^\s*((?:v\(|@)[^\s=]+)\s*=\s*([-+0-9.eE]+)\s*$", line)
    if m:
        values[m.group(1).lower()] = float(m.group(2))

def v(node):
    return values[f"v({node.lower()})"]

def cur(name):
    return values[f"@{name.lower()}[i]"] * 1e6  # A -> uA

rows = []
for rl, tag in [(100e3, "100"), (10e3, "10"), (5e3, "5")]:
    vp = VTH * rl / (RTH + rl)
    ilp = vp / rl * 1e6
    # Norton current-divider prediction, independent of the Thevenin formula.
    iln = IN * RTH / (RTH + rl)
    vth_sim, vno_sim = v(f"th_l{tag}"), v(f"no_l{tag}")
    ith_sim, ino_sim = cur(f"rl_th{tag}"), cur(f"rl_no{tag}")
    rn_sim = cur(f"rn_l{tag}")
    rows.append({
        "load_ohm": rl,
        "v_pred_V": vp,
        "v_thevenin_V": vth_sim,
        "v_norton_V": vno_sim,
        "v_diff_pct": (vno_sim - vth_sim) / vth_sim * 100,
        "il_pred_uA": ilp,
        "il_norton_divider_uA": iln,
        "il_thevenin_uA": ith_sim,
        "il_norton_uA": ino_sim,
        "rn_internal_uA": rn_sim,
        "kcl_in_minus_rn_minus_il_uA": IN - rn_sim - ino_sim,
        "series_rth_current_uA": cur(f"rth_l{tag}"),
    })

with OUT.open("w", newline="", encoding="utf-8") as f:
    w = csv.DictWriter(f, fieldnames=list(rows[0]))
    w.writeheader()
    for r in rows:
        w.writerow({k: (f"{x:.12g}" if isinstance(x, float) else x) for k, x in r.items()})

print(f"Vth={VTH} V  Rth=Rn={RTH:.0f} ohm  In={IN:.3f} uA")
print(f"open: Vth-side {v('th_oc'):.12f} V, Norton-side {v('no_oc'):.12f} V "
      f"(meter {METER:.0e} ohm predicts {VTH * METER / (METER + RTH):.12f} V)")
print(f"short: Thevenin {cur('vs_th'):.6f} uA, Norton {cur('vs_no'):.6f} uA")
for r in rows:
    print(f"RL={r['load_ohm']:>7.0f}  Vpred={r['v_pred_V']:.12f}  "
          f"Vth-form={r['v_thevenin_V']:.12f}  Norton-form={r['v_norton_V']:.12f}  "
          f"Vdiff={r['v_diff_pct']:+.3e}%  IL={r['il_norton_uA']:.6f} uA "
          f"(divider {r['il_norton_divider_uA']:.6f})  RN={r['rn_internal_uA']:.6f} uA  "
          f"KCL residual={r['kcl_in_minus_rn_minus_il_uA']:+.3e} uA")
print(f"diode load: Vth-form {v('th_d'):.12f} V, Norton-form {v('no_d'):.12f} V, "
      f"series {cur('rth_d'):.6f} uA, parallel {cur('rn_d'):.6f} uA, "
      f"sum {cur('rth_d') + cur('rn_d'):.6f} uA")
print(f"two Norton in parallel {v('px'):.12f} V, "
      f"one Norton {v('pe'):.12f} V, one Thevenin {v('thx'):.12f} V")
print(f"wrote {OUT.relative_to(HERE)}")
