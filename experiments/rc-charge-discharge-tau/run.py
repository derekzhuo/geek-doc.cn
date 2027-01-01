#!/usr/bin/env python3
"""运行 ngspice-47 批处理仿真并从原始数据线性插值提取 RC 关键数值。
用法：python3 run.py （在本目录生成 .log、raw_*.dat、干净的 *.dat 与 summary.json）
"""
import json, math, os, subprocess

HERE = os.path.dirname(os.path.abspath(__file__))

def run_ngspice(cir, log):
    p = subprocess.run(['ngspice', '-b', cir], cwd=HERE, capture_output=True, text=True)
    with open(os.path.join(HERE, log), 'w') as f:
        f.write(p.stdout + p.stderr)
    if p.returncode != 0:
        raise SystemExit(f'ngspice failed on {cir}: {p.returncode}')

def load_raw(name):
    lines = [l for l in open(os.path.join(HERE, name)).read().splitlines() if l.strip()]
    header = lines[0].split()
    rows = [[float(x) for x in l.split()] for l in lines[1:]]
    return header, rows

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
        out.append(f'{t:.6f} ' + ' '.join(f'{v:.6f}' for v in vals))
    with open(os.path.join(HERE, name), 'w') as f:
        f.write('\n'.join(out) + '\n')

run_ngspice('rc_square.cir', 'rc_square.log')
run_ngspice('rc_switch.cir', 'rc_switch.log')

# raw_square.dat: col0 time(s), col1 v(vs), col2 v(cap), col3 ic_ma (through R1)
_, sq = load_raw('raw_square.dat')
sq_ms = [[r[0] * 1e3, r[1], r[2], r[3]] for r in sq]
write_clean('rc_square.dat', ['t_ms', 'V_in_V', 'V_C_V', 'I_C_mA'], sq_ms, 0, 24, 0.005, [1, 2, 3])

# raw_switch.dat: col0 time(s), col1 v(cap), col2 ic_ma, col3 v(cc), col4 v(cd)
_, sw = load_raw('raw_switch.dat')
sw_ms = [[r[0] * 1e3, r[1], r[2], r[3], r[4]] for r in sw]
write_clean('rc_switch.dat', ['t_ms', 'V_C_V', 'I_C_mA', 'V_ctrl_chg', 'V_ctrl_dis'], sw_ms, 0, 16, 0.002, [1, 2, 3, 4])

pts = {}
for t in [0.5, 1, 2, 3, 4, 5]:
    pts[f'{t:g}ms'] = {
        'V_C_meas': round(interp(sq_ms, t, 2), 4),
        'V_C_theory': round(5 * (1 - math.exp(-t)), 4),
        'pct_theory': round(100 * (1 - math.exp(-t)), 2),
        'I_C_meas_mA': round(interp(sq_ms, t, 3), 4),
        'I_C_theory_mA': round(5 * math.exp(-t), 4),
    }
t_632 = crossing(sq_ms, 0, 3, 2, 5 * (1 - math.exp(-1)), True)
dis_368_t = crossing(sq_ms, 12, 16, 2, 5 * math.exp(-1), False)

# switch circuit: S_dis threshold cross at t0
t_sw = crossing(sw_ms, 10, 10.01, 4, 2.5, True)
vc_at_sw = interp(sw_ms, t_sw, 1)
# initial discharge current extrapolated back to t_sw (avoid switch transition 1us)
i_after = interp(sw_ms, t_sw + 0.002, 2)
tau_d_meas = crossing(sw_ms, t_sw, 12, 1, vc_at_sw / math.e, False) - t_sw
summary = {
    'model': {'R1_ohm': 1000, 'C1_uF': 1.0, 'Rd_ohm': 500, 'Vs_V': 5.0, 'SW_Ron_ohm': 0.01, 'SW_Vt': 2.5},
    'square_wave': {
        't_63_2pct_ms': round(t_632, 5),
        'points': pts,
        'discharge_t_36_8pct_ms': round(dis_368_t, 5),
        'discharge_elapsed_from_12ms_ms': round(dis_368_t - 12, 5),
        'vc_at_13ms': round(interp(sq_ms, 13, 2), 4),
    },
    'switch_circuit': {
        'vc_before_switch': round(interp(sw_ms, 9.99, 1), 5),
        'i_charge_end_mA': round(interp(sw_ms, 9.99, 2), 6),
        't_dis_switch_on_ms': round(t_sw, 5),
        'vc_at_switch_on': round(vc_at_sw, 5),
        'i_cap_at_switch_on_plus_2us_mA': round(i_after, 4),
        'vc_at_1tau_d_ms': round(interp(sw_ms, t_sw + 0.5, 1), 5),
        't_rel_vc_36_8pct_ms': round(tau_d_meas, 5),
        'tau_d_theory_ms': 0.5,
        'tau_c_theory_ms': 1.0,
    },
}
with open(os.path.join(HERE, 'summary.json'), 'w') as f:
    json.dump(summary, f, indent=2, ensure_ascii=False)
for raw in ('raw_square.dat', 'raw_switch.dat'):
    os.remove(os.path.join(HERE, raw))
print(json.dumps(summary, indent=2, ensure_ascii=False))
