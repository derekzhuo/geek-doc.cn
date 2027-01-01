#!/usr/bin/env python3
"""运行 ngspice-47 传管与两级 4:1 传管树仿真并提取关键电压、延迟。
用法：python3 run.py
"""
import json, math, os, re, subprocess

HERE = os.path.dirname(os.path.abspath(__file__))

def run_ngspice(cir, log):
    p = subprocess.run(['ngspice', '-b', cir], cwd=HERE, capture_output=True, text=True)
    txt = p.stdout + p.stderr
    with open(os.path.join(HERE, log), 'w') as f:
        f.write(txt)
    if p.returncode != 0:
        raise SystemExit(f'ngspice failed on {cir}: {p.returncode}')
    return txt

def load_raw(name):
    lines = [l for l in open(os.path.join(HERE, name)).read().splitlines() if l.strip()]
    return [[float(x) for x in l.split()] for l in lines[1:]]

def interp(rows, x, col):
    if x <= rows[0][0]: return rows[0][col]
    lo, hi = 0, len(rows) - 1
    while hi - lo > 1:
        mid = (lo + hi) // 2
        if rows[mid][0] <= x: lo = mid
        else: hi = mid
    x0, x1 = rows[lo][0], rows[hi][0]
    y0, y1 = rows[lo][col], rows[hi][col]
    return y0 + (y1 - y0) * (x - x0) / (x1 - x0)

def crossing(rows, t_start, t_end, col, target, rising=True):
    prev = None
    for r in rows:
        t = r[0]
        if t < t_start or t > t_end: continue
        v = r[col]
        if prev is not None:
            t0, v0 = prev
            if (rising and v0 < target <= v) or (not rising and v0 > target >= v):
                return t0 + (target - v0) * (t - t0) / (v - v0)
        prev = (t, v)
    return None

def write_clean(name, header, rows, t0, t1, step, cols_fn):
    out = [' '.join(header)]
    n = int(round((t1 - t0) / step))
    for i in range(n + 1):
        t = t0 + i * step
        vals = [interp(rows, t, c) for c in cols_fn]
        out.append(f'{t:.5f} ' + ' '.join(f'{v:.6f}' for v in vals))
    with open(os.path.join(HERE, name), 'w') as f:
        f.write('\n'.join(out) + '\n')

log_single = run_ngspice('single_pass.cir', 'single_pass.log')
# raw_single: col0 time(s), col1 v(in), col2 v(out)
sg = [[r[0] * 1e9, r[1], r[2]] for r in load_raw('raw_single.dat')]
# find DC op v(out) from log last occurrence
op_vals = re.findall(r'v\(out\)\s*=\s*([-+\d.eE]+)', log_single)
voh_dc = float(op_vals[-1]) if op_vals else None
voh = voh_dc or interp(sg, 10, 2)
vol = interp(sg, 45, 2)
tr50 = crossing(sg, 50, 60, 2, 0.5 * voh, True)
tr10 = crossing(sg, 50, 60, 2, 0.1 * voh, True)
tr90 = crossing(sg, 50, 60, 2, 0.9 * voh, True)
tf10 = crossing(sg, 20, 30, 2, 0.1 * voh, False)
t_f_in_50 = 20.25
t_r_in_50 = 50.25

write_clean('single_pass.dat', ['t_ns', 'V_in_V', 'V_out_V'], sg, 0, 90, 0.01, [1, 2])

log_mux = run_ngspice('mux4.cir', 'mux4.log')
# raw_mux: col0 time(s), col1 v(s1), col2 v(s0), col3 v(y), col4 v(a), col5 v(b)
mx = [[r[0] * 1e9, r[1], r[2], r[3], r[4], r[5]] for r in load_raw('raw_mux.dat')]
write_clean('mux4.dat', ['t_ns', 'S1_V', 'S0_V', 'Y_V', 'A_V', 'B_V'], mx, 0, 300, 0.05, [1, 2, 3, 4, 5])

# parse four op blocks
op_blocks = {}
for m in re.finditer(r'CODE_(00|01|10|11)([\s\S]*?)(?=CODE_(?:00|01|10|11)|ngspice-47 done)', log_mux):
    code = m.group(1)
    body = m.group(2)
    vals = {}
    for key in ['v(y)', 'v(a)', 'v(b)']:
        mm = re.search(re.escape(key) + r'\s*=\s*([-+\d.eE]+)', body)
        vals[key] = (0.0 if abs(float(mm.group(1))) < 1e-12 else round(float(mm.group(1)), 6)) if mm else None
    op_blocks[code] = vals

vy_01 = interp(mx, 190, 3)
y_cross_up_50 = crossing(mx, 99.5, 120, 3, 0.5 * vy_01, True)
y_cross_up_10 = crossing(mx, 99.5, 120, 3, 0.1 * vy_01, True)
y_cross_up_90 = crossing(mx, 99.5, 120, 3, 0.9 * vy_01, True)
y_cross_dn_50 = crossing(mx, 198.5, 220, 3, 0.5 * vy_01, False)

VTO, GAMMA, PHI, VDD = 0.7, 0.4, 0.6, 3.3
vth_eff = VTO + GAMMA * (math.sqrt(PHI + voh) - math.sqrt(PHI))

summary = {
    'model': {'name': 'NMOS level=1', 'VTO': VTO, 'KP_A_V2': 200e-6, 'GAMMA': GAMMA, 'PHI': PHI, 'W_single_um': 0.2, 'W_tree_um': 1, 'L_um': 1, 'VDD_V': VDD, 'CL_fF': 20},
    'single_pass': {
        'VOH_V': round(voh, 5),
        'VOH_85ns_V': round(interp(sg, 85, 2), 5),
        'VOL_V': vol,
        'VOL_at_45ns_V': round(vol, 9),
        'loss_VDD_minus_VOH_V': round(VDD - voh, 5),
        'Vth0_ideal_high_V': round(VDD - VTO, 4),
        'Vth_body_eff_V': round(vth_eff, 5),
        'body_effect_extra_V': round(vth_eff - VTO, 5),
        'VDD_minus_Vth_eff_V': round(VDD - vth_eff, 5),
        'rise_delay_50pct_from_in50_ns': round(tr50 - t_r_in_50, 4),
        'rise_delay_50pct_from_edge_start_ns': round(tr50 - 50.0, 4),
        'v_out_at_70ns_V': round(interp(sg, 70, 2), 5),
        'v_out_at_50_0_V': round(interp(sg, 50.0, 2), 5),
        'rise_10_90_ns': round(tr90 - tr10, 4),
        'rise_to_90pct_from_in50_ns': round(tr90 - t_r_in_50, 4),
        'fall_to_10pct_from_in50_ns': round(tf10 - t_f_in_50, 4),
        't_rise50_abs_ns': round(tr50, 4),
        't_rise90_abs_ns': round(tr90, 4),
        't_fall10_abs_ns': round(tf10, 4),
    },
    'mux_tree': {
        'transient_Y_00_V': round(interp(mx, 90, 3), 5),
        'transient_Y_01_V': round(vy_01, 5),
        'transient_Y_11_V': round(interp(mx, 290, 3), 5),
        'unselected_node_B_at_00_V': round(interp(mx, 90, 5), 5),
        'node_A_at_01_V': round(interp(mx, 190, 4), 5),
        'loss_VDD_minus_Y01_V': round(VDD - vy_01, 5),
        'sel01_Y50_abs_ns': round(y_cross_up_50, 4),
        'sel01_delay_Y50_from_S0_start_ns': round(y_cross_up_50 - 100.0, 4),
        'sel01_Y_rise_10_90_ns': round(y_cross_up_90 - y_cross_up_10, 4),
        'sel11_Y50_fall_abs_ns': round(y_cross_dn_50, 4),
        'sel11_delay_Y50_from_S1_start_ns': round(y_cross_dn_50 - 200.0, 4),
        'op_codes': {k: v for k, v in op_blocks.items()},
    },
}
with open(os.path.join(HERE, 'summary.json'), 'w') as f:
    json.dump(summary, f, indent=2, ensure_ascii=False)
for raw in ('raw_single.dat', 'raw_mux.dat'):
    os.remove(os.path.join(HERE, raw))
print(json.dumps(summary, indent=2, ensure_ascii=False))
