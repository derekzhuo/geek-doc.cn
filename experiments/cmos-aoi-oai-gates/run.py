#!/usr/bin/env python3
"""Run AOI21 Level-1 ngspice transient + 8-state .op verification and parse results.

Usage (in this directory):
    python3 run.py
Requires: ngspice (tested with ngspice-47), Python 3 standard library only.
"""
import json
import os
import re
import subprocess
from pathlib import Path

HERE = Path(__file__).resolve().parent
ANSI = re.compile(r"\x1b\[[0-9;?]*[A-Za-z]")


def run_ngspice(cir):
    log = HERE / (Path(cir).stem + ".log")
    env = dict(os.environ, NO_COLOR="1")
    proc = subprocess.run(
        ["ngspice", "-b", cir], cwd=HERE, env=env,
        stdout=subprocess.PIPE, stderr=subprocess.STDOUT, text=True, check=True,
    )
    clean = ANSI.sub("", proc.stdout).replace("\r", "")
    log.write_text(clean, encoding="utf-8")
    return clean


def parse_measures(log):
    out = {}
    pat = re.compile(r"^([a-z][a-z0-9_]*)\s*=\s*([-+0-9.eE]+)(?:\s+at=\s*([-+0-9.eE]+))?"
                     r"(?:\s+targ=\s*([-+0-9.eE]+)\s+trig=\s*([-+0-9.eE]+))?", re.M)
    for m in pat.finditer(log):
        name, val = m.group(1), float(m.group(2))
        entry = {"value": val}
        if m.group(3) is not None:
            entry["at_s"] = float(m.group(3))
        if m.group(4) is not None:
            entry["targ_s"] = float(m.group(4))
            entry["trig_s"] = float(m.group(5))
        out[name] = entry
    return out


def parse_op_blocks(log):
    blocks = {}
    chunks = re.split(r"OP_ABC=(\d{3})", log)
    for i in range(1, len(chunks), 2):
        abc, body = chunks[i], chunks[i + 1]
        vals = dict((k, float(v)) for k, v in re.findall(r"(v\([abcy]\)|v\((?:n_ab|p_top)\)|i\(vdd\))\s*=\s*([-+0-9.eE]+)", body))
        blocks[abc] = vals
    return blocks


def read_dat(path):
    lines = path.read_text(encoding="utf-8").splitlines()
    header = lines[0].split()
    rows = [[float(x) for x in line.split()] for line in lines[1:] if line.strip()]
    return header, rows


def main():
    tran_log = run_ngspice("aoi21_tran.cir")
    op_log = run_ngspice("aoi21_op.cir")
    m = parse_measures(tran_log)
    op = parse_op_blocks(op_log)
    header, rows = read_dat(HERE / "aoi21_tran.dat")
    ns = 1e-9

    truth = {}
    all_match = True
    for abc in sorted(op):
        v = op[abc]
        a, b, c = int(abc[0]), int(abc[1]), int(abc[2])
        y_ideal = 0 if ((a and b) or c) else 1
        vy = v["v(y)"]
        y_sim = 1 if vy > 1.65 else 0
        ok = (y_sim == y_ideal)
        all_match = all_match and ok
        truth[abc] = {
            "y_ideal": y_ideal, "y_sim_logic": y_sim, "v_y_V": vy,
            "i_vdd_A": v["i(vdd)"], "v_n_ab_V": v["v(n_ab)"], "v_p_top_V": v["v(p_top)"],
            "match": ok,
        }

    summary = {
        "function": "Y = NOT((A AND B) OR C)",
        "models": {"NMOS": "level=1 VTO=0.7 KP=200u", "PMOS": "level=1 VTO=-0.7 KP=80u"},
        "vdd_V": 3.3, "CL_F": 1e-12, "NMOS_WL": "W=4u L=1u", "PMOS_WL": "W=8u L=1u",
        "delays_ns": {
            "tpHL_c_single_nmos": m["tphl_c"]["value"] / ns,
            "tpHL_ab_nmos_stack": m["tphl_ab"]["value"] / ns,
            "tpLH_c_pm1": m["tplh_c"]["value"] / ns,
            "tpLH_c2_pm2": m["tplh_c2"]["value"] / ns,
            "tfall_c_10_90": m["tfall_c"]["value"] / ns,
            "tfall_ab_10_90": m["tfall_ab"]["value"] / ns,
            "trise_c1_10_90": m["trise_c1"]["value"] / ns,
            "trise_c2_10_90": m["trise_c2"]["value"] / ns,
        },
        "edges_s": {
            "fall_c_trig": m["tphl_c"]["trig_s"], "fall_c_targ": m["tphl_c"]["targ_s"],
            "fall_ab_trig": m["tphl_ab"]["trig_s"], "fall_ab_targ": m["tphl_ab"]["targ_s"],
            "rise_c1_trig": m["tplh_c"]["trig_s"], "rise_c1_targ": m["tplh_c"]["targ_s"],
            "rise_c2_trig": m["tplh_c2"]["trig_s"], "rise_c2_targ": m["tplh_c2"]["targ_s"],
        },
        "internal_nodes_V": {
            "v_n_ab_at_ab_50pct": m["v_nab_at50"]["value"],
            "v_p_top_at_rise_50pct": m["v_ptop_at50"]["value"],
        },
        "supply_current": {
            "iavg_vdd_A": m["iavg_vdd"]["value"],
            "ipeak_vdd_mag_A": -m["ipeak_vdd"]["value"],
        },
        "op_truth": truth,
        "all_8_match_ideal": all_match,
        "dat_columns": header,
        "dat_rows": len(rows),
    }
    (HERE / "results.json").write_text(json.dumps(summary, indent=2, ensure_ascii=False), encoding="utf-8")
    print(json.dumps(summary, indent=2, ensure_ascii=False))


if __name__ == "__main__":
    main()
