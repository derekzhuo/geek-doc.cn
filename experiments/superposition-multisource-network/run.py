#!/usr/bin/env python3
"""叠加定理多源 T 形网络 ngspice-47 批处理实验。
拓扑：节点 A 对地接 R3=1kΩ；支路 1 为 R1=2kΩ 串 V1=10V（上正下负，b1=+10V）；
支路 2 为 R2=3kΩ 串 V2=6V（上负下正，b2=-6V，使两支路对 R3 的分量方向相反）。
置零方式：不参与本轮的理想电压源直接从网表移除，原位置用导线短接（保留其串联电阻）。
运行方式：python3 run.py
"""
import json
import os
import subprocess

HERE = os.path.dirname(os.path.abspath(__file__))
NGSPICE = os.environ.get("NGSPICE", "ngspice")
R1, R2, R3 = 2000.0, 3000.0, 1000.0
V1, V2 = 10.0, 6.0  # V2 在电路中上负下正，故节点 b2 = -6 V


def branch_net(mode):
    # mode: both / v1_only / v2_only；i(v_s1/2/3) 均以「离开节点 A 向下」为正方向
    # V1 置零时直接用同名地节点 0 导线短接 R1 下端，不引入多余器件
    if mode == "v2_only":
        s1 = f"V_S1 a n1a 0\nR1 n1a 0 {R1}\n"
    elif mode == "v1_only":
        s1 = f"V_S1 a n1a 0\nR1 n1a b1 {R1}\nV1 b1 0 DC 10\n"
    else:
        s1 = f"V_S1 a n1a 0\nR1 n1a b1 {R1}\nV1 b1 0 DC 10\n"

    if mode == "v1_only":
        s2 = f"V_S2 a n2a 0\nR2 n2a 0 {R2}\n"
    else:
        s2 = f"V_S2 a n2a 0\nR2 n2a b2 {R2}\nV2 0 b2 DC 6\n"
    s3 = f"V_S3 a n3a 0\nR3 n3a 0 {R3}\n"
    return s1 + s2 + s3


def run_case(name, body, vectors, analysis="op"):
    cir = os.path.join(HERE, f"{name}.cir")
    dat = os.path.join(HERE, f"{name}.dat")
    log = os.path.join(HERE, f"{name}.log")
    ctrl = (".control\nop\n" if analysis == "op" else ".control\n" + analysis + "\n")
    ctrl += "set wr_singlescale\n"
    ctrl += "".join(f"let {k} = {expr}\n" for k, expr in vectors.get("lets", {}).items())
    ctrl += "wrdata " + os.path.basename(dat) + " " + " ".join(vectors["cols"]) + "\n.endc\n"
    with open(cir, "w", encoding="utf-8") as f:
        f.write(f"{name}\n{body.strip()}\n{ctrl}.end\n")
    logp = os.path.join(HERE, f"{name}.log")
    with open(logp, "w", encoding="utf-8") as lf:
        res = subprocess.run([NGSPICE, "-b", os.path.basename(cir)], cwd=HERE, stdout=lf,
                             stderr=subprocess.STDOUT, timeout=60)
    if res.returncode != 0:
        raise RuntimeError(f"ngspice failed for {name}")
    rows = []
    with open(dat, "r", encoding="utf-8") as df:
        for line in df:
            if line.strip():
                vals = [float(x) for x in line.split()]
                rows.append(vals)
    return rows


def main():
    os.chdir(HERE)
    lets = {"pl_r3": "v(a)*i(v_s3)"}
    cols = ["v(a)", "i(v_s3)", "i(v_s1)", "i(v_s2)", "pl_r3"]
    states = {}
    for mode in ["both", "v1_only", "v2_only"]:
        row = run_case(f"state_{mode}", branch_net(mode),
                       {"cols": cols, "lets": lets})[0][1:]
        ua, i3, ir1, ir2, pr3 = row
        states[mode] = {
            "va_v": ua, "i3_ma": i3 * 1e3, "i_r1_branch_ma": ir1 * 1e3,
            "i_r2_branch_ma": ir2 * 1e3, "pr3_mw": pr3 * 1e3,
        }
    # 交叉验证：V2 置零用理想 0 V 电压源与直接导线短接结果应完全一致
    body_vsrc0 = (f"V_S1 a n1a 0\nR1 n1a b1 {R1}\nV1 b1 0 DC 10\n"
                  f"V_S2 a n2a 0\nR2 n2a b2 {R2}\nV2 b2 0 DC 0\n"
                  f"V_S3 a n3a 0\nR3 n3a 0 {R3}\n")
    r0 = run_case("state_v2_vsrc0", body_vsrc0, {"cols": cols, "lets": lets})[0][1:]
    states["v2_vsrc0_check_i3_ma"] = r0[1] * 1e3

    i1 = states["v1_only"]["i3_ma"]
    i2 = states["v2_only"]["i3_ma"]
    it = states["both"]["i3_ma"]
    ua1 = states["v1_only"]["va_v"]
    ua2 = states["v2_only"]["va_v"]
    uat = states["both"]["va_v"]
    pr3_parts_sum = states["v1_only"]["pr3_mw"] + states["v2_only"]["pr3_mw"]
    pr3_total = states["both"]["pr3_mw"]
    cross_mw = 2.0 * (i1 * 1e-3) * (i2 * 1e-3) * R3 * 1e3
    # 理论解析值（精确分数）
    r23 = R2 * R3 / (R2 + R3)
    ua1_th = V1 * r23 / (R1 + r23)
    r13 = R1 * R3 / (R1 + R3)
    ua2_th = -V2 * r13 / (R2 + r13)
    theory = {
        "va1_v": ua1_th, "i1_ma": ua1_th / R3 * 1e3,
        "va2_v": ua2_th, "i2_ma": ua2_th / R3 * 1e3,
        "va_total_v": ua1_th + ua2_th, "i_total_ma": (ua1_th + ua2_th) / R3 * 1e3,
        "pr3_total_mw": ((ua1_th + ua2_th) / R3) ** 2 * R3 * 1e3,
        "pr3_parts_sum_mw": (ua1_th / R3) ** 2 * R3 * 1e3 + (ua2_th / R3) ** 2 * R3 * 1e3,
    }

    # 扫描 V1（0~15 V，步长 0.25 V）：V2 保持双源在场 vs V2 短接置零
    sweep_both = run_case("sweep_v1_both", branch_net("both"),
                          {"cols": ["v(a)", "i(v_s3)", "pl_r3"], "lets": lets},
                          analysis="dc V1 0 15 0.25")
    sweep_short = run_case("sweep_v1_v2short", branch_net("v1_only"),
                           {"cols": ["v(a)", "i(v_s3)", "pl_r3"], "lets": lets},
                           analysis="dc V1 0 15 0.25")
    sweep_rows = []
    with open(os.path.join(HERE, "sweep_v1.dat"), "w", encoding="utf-8") as f:
        f.write("# V1_V  VA_both_V  I3_both_mA  PR3_both_mW  I3_short_mA\n")
        for (v1a, ua_b, i3_b, p_b), (_, ua_s, i3_s, _) in zip(sweep_both, sweep_short):
            sweep_rows.append({"v1": round(v1a, 6), "i3_both_ma": round(i3_b * 1e3, 6),
                               "ua_both_v": round(ua_b, 6), "i3_short_ma": round(i3_s * 1e3, 6)})
            f.write(f"{v1a:.4f} {ua_b:.8f} {i3_b*1e3:.8f} {p_b*1e3:.8f} {i3_s*1e3:.8f}\n")

    with open(os.path.join(HERE, "states.dat"), "w", encoding="utf-8") as f:
        f.write("# state  VA_V  I3_mA(down ref)  I_R1_fromA_mA  I_R2_fromA_mA  PR3_mW\n")
        for k in ["v1_only", "v2_only", "both"]:
            s = states[k]
            f.write(f"{k} {s['va_v']:.8f} {s['i3_ma']:.8f} {s['i_r1_branch_ma']:.8f} "
                    f"{s['i_r2_branch_ma']:.8f} {s['pr3_mw']:.8f}\n")

    summary = {
        "ngspice": "ngspice-47",
        "params": {"V1_V": V1, "R1_ohm": R1, "V2_V": V2, "V2_polarity": "上负下正（b2=-6V）",
                   "R2_ohm": R2, "R3_ohm": R3, "I3_ref": "节点 A 经 R3 流向地（向下）为正"},
        "states": states,
        "sum_check": {
            "i_sum_ma": i1 + i2, "i_total_ma": it, "i_diff_ma": i1 + i2 - it,
            "va_sum_v": ua1 + ua2, "va_total_v": uat, "va_diff_v": ua1 + ua2 - uat,
            "pr3_total_mw": pr3_total, "pr3_parts_sum_mw": pr3_parts_sum,
            "pr3_cross_mw": cross_mw, "pr3_ratio": pr3_total / pr3_parts_sum,
        },
        "theory": theory,
        "sweep_count": len(sweep_rows),
        "sweep_sample": [sweep_rows[0], sweep_rows[20], sweep_rows[40], sweep_rows[-1]],
        "sweep_rows": sweep_rows,
    }
    with open(os.path.join(HERE, "summary.json"), "w", encoding="utf-8") as f:
        json.dump(summary, f, indent=2, ensure_ascii=False)
    print(json.dumps(summary, indent=2, ensure_ascii=False))


if __name__ == "__main__":
    main()
