#!/usr/bin/env python3
"""Run NAND2/NOR2 Level-1 ngspice simulations and parse measured results.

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
    chunks = re.split(r"OP_AB=(\d{2})", log)
    for i in range(1, len(chunks), 2):
        ab, body = chunks[i], chunks[i + 1]
        vals = dict((k, float(v)) for k, v in re.findall(r"(v\([a-z_0-9]+\)|i\(vdd_[nr]\))\s*=\s*([-+0-9.eE]+)", body))
        blocks[ab] = vals
    return blocks


def read_dat(path):
    lines = path.read_text(encoding="utf-8").splitlines()
    header = lines[0].split()
    rows = [[float(x) for x in line.split()] for line in lines[1:] if line.strip()]
    return header, rows


def main():
    tran_log = run_ngspice("nand_nor_tran.cir")
    op_log = run_ngspice("nand_nor_op.cir")
    m = parse_measures(tran_log)
    op = parse_op_blocks(op_log)
    header, rows = read_dat(HERE / "nand_nor_tran.dat")

    ns = 1e-9
    summary = {
        "models": {"NMOS": "level=1 VTO=0.7 KP=200u", "PMOS": "level=1 VTO=-0.7 KP=80u"},
        "vdd_V": 3.3, "CL_F": 1e-12, "NMOS_WL": "W=4u L=1u", "PMOS_WL": "W=8u L=1u",
        "delays_ns": {
            "nand_tpHL": m["tphl_nand"]["value"] / ns,
            "nand_tpLH": m["tplh_nand"]["value"] / ns,
            "nor_tpLH": m["tplh_nor"]["value"] / ns,
            "nor_tpHL": m["tphl_nor"]["value"] / ns,
            "nand_fall_10_90": m["tfall_nand"]["value"] / ns,
            "nand_rise_10_90": m["trise_nand"]["value"] / ns,
            "nor_rise_10_90": m["trise_nor"]["value"] / ns,
            "nor_fall_10_90": m["tfall_nor"]["value"] / ns,
        },
        "edges_s": {
            "nand_fall_trig": m["tphl_nand"]["trig_s"], "nand_fall_targ": m["tphl_nand"]["targ_s"],
            "nand_rise_trig": m["tplh_nand"]["trig_s"], "nand_rise_targ": m["tplh_nand"]["targ_s"],
            "nor_rise_trig": m["tplh_nor"]["trig_s"], "nor_rise_targ": m["tplh_nor"]["targ_s"],
            "nor_fall_trig": m["tphl_nor"]["trig_s"], "nor_fall_targ": m["tphl_nor"]["targ_s"],
        },
        "internal_nodes_V": {
            "nand_mid_at_50pct": m["v_mid_nand"]["value"],
            "nor_ps_at_50pct": m["v_mid_nor"]["value"],
            "nor_y_max_with_one_pmos": m["vmax_nor_1pmos"]["value"],
            "nand_y_min_or_max_01": m["vmax_nand_01"]["value"],
        },
        "supply_current": {
            "nand_iavg_A": m["iavg_nand"]["value"],
            "nor_iavg_A": m["iavg_nor"]["value"],
            "nand_ipeak_mag_A": -m["ipeak_nand"]["value"],
            "nor_ipeak_mag_A": -m["ipeak_nor"]["value"],
        },
        "op_truth": {},
        "dat_columns": header,
        "dat_rows": len(rows),
    }
    for ab, v in sorted(op.items()):
        a, b = int(ab[0]), int(ab[1])
        exp_nand = 0 if (a == 1 and b == 1) else 1
        exp_nor = 1 if (a == 0 and b == 0) else 0
        vn, vr = v["v(y_nand)"], v["v(y_nor)"]
        ok = (vn > 1.65) == bool(exp_nand) and (vr > 1.65) == bool(exp_nor)
        summary["op_truth"][ab] = {
            "y_nand_V": vn, "y_nor_V": vr,
            "i_vdd_n_A": v["i(vdd_n)"], "i_vdd_r_A": v["i(vdd_r)"],
            "n_nand_mid_V": v["v(n_nand_mid)"], "n_nor_ps_V": v["v(n_nor_ps)"],
            "expected_nand": exp_nand, "expected_nor": exp_nor, "match": ok,
        }
    (HERE / "results.json").write_text(json.dumps(summary, indent=2, ensure_ascii=False), encoding="utf-8")
    print(json.dumps(summary, indent=2, ensure_ascii=False))


if __name__ == "__main__":
    main()
