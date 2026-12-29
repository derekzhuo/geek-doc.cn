#!/usr/bin/env python3
"""Parse ngspice raw output and compare Thevenin predictions against simulation."""
import re
import sys
from pathlib import Path

LOG = Path(__file__).parent / "results" / "run.log"
OUT = Path(__file__).parent / "results" / "compare.csv"

CASES = [
    # name, R1, R2, RL (None = open), sim node
    ("S_OC",    10_000, 10_000, None,      "s_oc"),
    ("S_RL100k",10_000, 10_000, 100_000,   "s_l100"),
    ("S_RL10k", 10_000, 10_000, 10_000,    "s_l10"),
    ("A_OC",    30_000, 10_000, None,      "a_oc"),
    ("A_RL100k",30_000, 10_000, 100_000,   "a_l100"),
    ("A_RL10k", 30_000, 10_000, 10_000,    "a_l10"),
]


def parse_values(text):
    values = {}
    for name, val in re.findall(r"^(v\([a-z0-9_]+\)|@[a-z0-9_]+\[i\]) = ([-+0-9.eE]+)$", text, re.M):
        values[name] = float(val)
    return values


def main():
    if not LOG.exists():
        sys.exit(f"missing {LOG}; run 'make results' first")
    v = parse_values(LOG.read_text(encoding="utf-8", errors="replace"))
    rows = ["case,Vin_V,R1_ohm,R2_ohm,RL_ohm,Vth_V,Rth_ohm,V_thevenin_V,V_ngspice_V,droop_vs_Vth_pct,pred_vs_sim_pct,I_load_A"]
    for name, r1, r2, rl, node in CASES:
        vin = v["v(vin)"]
        vth = vin * r2 / (r1 + r2)
        rth = r1 * r2 / (r1 + r2)
        sim = v[f"v({node})"]
        pred = vth if rl is None else vth * rl / (rth + rl)
        droop = (pred - vth) / vth * 100.0
        err = (pred - sim) / sim * 100.0 if sim else float("nan")
        iload = 0.0 if rl is None else sim / rl
        print(f"{name:9s} Vin={vin:.3f} V  Vth={vth:.6f} V  Rth={rth:.1f} ohm  "
              f"RL={'open' if rl is None else f'{rl} ohm':>9s}  "
              f"Vpred={pred:.9f} V  Vsim={sim:.9f} V  "
              f"droop={droop:+.4f}%  pred-sim={err:+.3e}%  Iload={iload:.9e} A")
        rows.append(f"{name},{vin:.6f},{r1},{r2},{rl or ''},{vth:.9f},{rth:.3f},{pred:.12f},{sim:.12f},{droop:+.6f},{err:+.9e},{iload:.12e}")
    OUT.write_text("\n".join(rows) + "\n", encoding="utf-8")
    print(f"\nWrote {OUT.relative_to(Path(__file__).parent)}")


if __name__ == "__main__":
    main()
