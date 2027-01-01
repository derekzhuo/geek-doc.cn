#!/usr/bin/env python3
"""诺顿/戴维南等效 ngspice-47 批处理实验：多负载 .op + 开路/短路 + 端口伏安扫描。
运行方式：python3 run.py（在当前脚本所在目录生成 .cir / .log / .dat / summary.json）
"""
import json
import math
import os
import re
import subprocess

HERE = os.path.dirname(os.path.abspath(__file__))
NGSPICE = os.environ.get("NGSPICE", "ngspice")
IN_A = 12e-3
RN = 1000.0
VT = IN_A * RN  # 12 V
RT = RN
STD_RLS = [100, 250, 500, 1000, 2000, 5000]
GRID_RLS = sorted(set(STD_RLS + [
    120, 150, 180, 300, 400, 600, 750, 900, 1200, 1500, 1750, 2500,
    3000, 3500, 4000, 4500,
]))


def run_case(name, body, vectors, analysis="op"):
    cir = os.path.join(HERE, f"{name}.cir")
    dat = os.path.join(HERE, f"{name}.dat")
    log = os.path.join(HERE, f"{name}.log")
    ctrl = (
        ".control\n"
        "op\n" if analysis == "op" else ".control\n" + analysis + "\n"
    )
    ctrl += "set wr_singlescale\n"
    ctrl += "".join(f"let {k} = {expr}\n" for k, expr in vectors.get("lets", {}).items())
    cols = vectors["cols"]
    ctrl += "wrdata " + os.path.basename(dat) + " " + " ".join(cols) + "\n.endc\n"
    text = f"{name}\n{body.strip()}\n{ctrl}.end\n"
    with open(cir, "w", encoding="utf-8") as f:
        f.write(text)
    with open(log, "w", encoding="utf-8") as lf:
        res = subprocess.run([NGSPICE, "-b", os.path.basename(cir)], cwd=HERE, stdout=lf,
                             stderr=subprocess.STDOUT, timeout=60)
    if res.returncode != 0:
        raise RuntimeError(f"ngspice failed for {name}, see {log}")
    rows = []
    with open(dat, "r", encoding="utf-8") as df:
        for line in df:
            line = line.strip()
            if line:
                vals = [float(x) for x in line.split()]
                rows.append(vals[1:])  # 首列为 scale
    return rows


def load_pair(rl):
    # 诺顿：I_N 由地指向 out（正电流注入上母线），R_N 并联，V_S 为 0 V 电流表
    n_body = f"""
I_N 0 out DC {IN_A}
R_N out 0 {RN}
V_S out nload 0
R_L nload 0 {rl}
"""
    t_body = f"""
V_T nsrc 0 DC {VT}
R_T nsrc out {RT}
V_S out nload 0
R_L nload 0 {rl}
"""
    cols = ["v(out)", "i(v_s)", "pl", "pint", "psrc"]
    n_lets = {"pl": "v(out)*i(v_s)", "pint": "v(out)^2/1000", "psrc": "v(out)*0.012"}
    t_lets = {"pl": "v(out)*i(v_s)", "pint": "(12-v(out))^2/1000", "psrc": "12*i(v_s)"}
    n = run_case(f"norton_rl_{rl:g}", n_body,
                 {"cols": cols, "lets": n_lets})[0]
    t = run_case(f"thevenin_rl_{rl:g}", t_body,
                 {"cols": cols, "lets": t_lets})[0]
    keys = ("uo_v", "il_a", "pl_w", "p_int_w", "p_src_w")
    nd = dict(zip(keys, n))
    td = dict(zip(keys, t))
    il_th = IN_A * RN / (RN + rl)
    uo_th = il_th * rl
    return {
        "rl_ohm": rl,
        "norton": nd,
        "thevenin": td,
        "theory_il_a": il_th,
        "theory_uo_v": uo_th,
        "theory_pl_w": il_th * il_th * rl,
        "diff_il_a": nd["il_a"] - td["il_a"],
        "err_vs_theory_rel": abs(nd["il_a"] - il_th) / il_th,
    }


def main():
    os.chdir(HERE)
    loads = [load_pair(rl) for rl in STD_RLS]
    grid = []
    for rl in GRID_RLS:
        d = load_pair(rl)
        grid.append({
            "rl": rl,
            "il_ma": round(d["norton"]["il_a"] * 1e3, 6),
            "uo_v": round(d["norton"]["uo_v"], 6),
            "il_the_ma": round(d["thevenin"]["il_a"] * 1e3, 6),
            "pl_mw": round(d["norton"]["pl_w"] * 1e3, 6),
        })
    # 开路（不接负载）与短路（理想 0 V 电压表短接端口）
    oc_n = run_case("norton_open", f"I_N 0 out DC {IN_A}\nR_N out 0 {RN}\n",
                    {"cols": ["v(out)"], "lets": {}})[0][0]
    oc_t = run_case("thevenin_open", f"V_T nsrc 0 DC {VT}\nR_T nsrc out {RT}\n",
                    {"cols": ["v(out)"], "lets": {}})[0][0]
    sc_n = run_case("norton_short", f"I_N 0 out DC {IN_A}\nR_N out 0 {RN}\nV_S out 0 0\n",
                    {"cols": ["i(v_s)", "v(out)"], "lets": {}})[0]
    sc_t = run_case("thevenin_short", f"V_T nsrc 0 DC {VT}\nR_T nsrc out {RT}\nV_S out 0 0\n",
                    {"cols": ["i(v_s)", "v(out)"], "lets": {}})[0]

    # 端口伏安扫描：外加测试源 V_TEST 驱动端口 out，横轴 U_o、纵轴 I_L = i(V_TEST)
    sweep_n = run_case(
        "port_iv_norton",
        f"I_N 0 out DC {IN_A}\nR_N out 0 {RN}\nV_TEST out 0 DC 0\n",
        {"cols": ["v(out)", "i(v_test)"]}, analysis="dc V_TEST 0 12 0.25")
    sweep_t = run_case(
        "port_iv_thevenin",
        f"V_T nsrc 0 DC {VT}\nR_T nsrc out {RT}\nV_TEST out 0 DC 0\n",
        {"cols": ["v(out)", "i(v_test)"]}, analysis="dc V_TEST 0 12 0.25")
    iv_pairs = []
    with open(os.path.join(HERE, "port_iv.dat"), "w", encoding="utf-8") as f:
        f.write("# Uo_V  IL_norton_mA  IL_thevenin_mA\n")
        for (uo_n, i_n), (uo_t, i_t) in zip(sweep_n, sweep_t):
            iv_pairs.append({"uo_v": round(uo_n, 6), "i_n_ma": round(i_n * 1e3, 6),
                             "i_t_ma": round(i_t * 1e3, 6)})
            f.write(f"{uo_n:.6f} {i_n*1e3:.6f} {i_t*1e3:.6f}\n")

    # 干净的人读数据表 loads.dat
    with open(os.path.join(HERE, "loads.dat"), "w", encoding="utf-8") as f:
        f.write("# RL_ohm  IL_N_mA  Uo_N_V  PL_N_mW  IL_T_mA  Uo_T_V  IL_theory_mA  rel_err\n")
        for d in loads:
            f.write(f"{d['rl_ohm']:g} {d['norton']['il_a']*1e3:.6f} "
                    f"{d['norton']['uo_v']:.6f} {d['norton']['pl_w']*1e3:.6f} "
                    f"{d['thevenin']['il_a']*1e3:.6f} {d['thevenin']['uo_v']:.6f} "
                    f"{d['theory_il_a']*1e3:.6f} {d['err_vs_theory_rel']:.3e}\n")

    summary = {
        "ngspice": "ngspice-47",
        "params": {"I_N_mA": IN_A * 1e3, "R_N_ohm": RN, "V_T_V": VT, "R_T_ohm": RT},
        "open_circuit_uo_v": {"norton": oc_n, "thevenin": oc_t},
        "short_circuit_il_ma": {"norton": sc_n[0] * 1e3, "thevenin": sc_t[0] * 1e3},
        "loads": loads,
        "rl_grid": grid,
        "port_iv_max_diff_ma": max(abs(p["i_n_ma"] - p["i_t_ma"]) for p in iv_pairs),
        "iv_points": len(iv_pairs),
    }
    with open(os.path.join(HERE, "summary.json"), "w", encoding="utf-8") as f:
        json.dump(summary, f, indent=2, ensure_ascii=False)
    print(json.dumps(summary, indent=2, ensure_ascii=False))


if __name__ == "__main__":
    main()
