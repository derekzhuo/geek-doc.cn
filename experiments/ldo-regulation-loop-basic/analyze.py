#!/usr/bin/env python3
"""Parse ngspice raw wrdata CSVs into tidy CSVs and extract LDO loop metrics.

No third-party dependencies. Run after `make` (or `make results`).
"""
import csv
import cmath
import math
import os
import re

ROOT = os.path.dirname(os.path.abspath(__file__))
RES = os.path.join(ROOT, 'results')


def parse_paired_csv(path, names):
    """ngspice wrdata with multiple vectors writes (time, value) pairs per vector."""
    rows = []
    with open(path) as f:
        for line in f:
            vals = [float(x) for x in line.split()]
            if len(vals) != 2 * len(names):
                raise ValueError(f'{path}: expected {2*len(names)} columns, got {len(vals)}')
            rec = dict(zip(names, [vals[1 + 2 * i] for i in range(len(names))]))
            rec['time'] = vals[0]
            rows.append(rec)
    return rows


def measure(log_path):
    out = {}
    with open(log_path) as f:
        for m in re.finditer(r'^(\w+)\s+=\s+([-+0-9.eE]+)(?:\s+at=\s+([-+0-9.eE]+))?', f.read(), re.M):
            out[m.group(1).lower()] = float(m.group(2))
            if m.group(3):
                out[m.group(1).lower() + '_at'] = float(m.group(3))
    return out


def write_csv(path, header, rows):
    with open(path, 'w', newline='') as f:
        w = csv.writer(f)
        w.writerow(header)
        w.writerows(rows)


def ac_loop(path):
    """Return ratio from series injection: T = -v(vfb)/v(ea_in)."""
    out = []
    with open(path) as f:
        for line in f:
            v = [float(x) for x in line.split()]
            freq = v[0]
            vfb = complex(v[4], v[6])
            ea = complex(v[8], v[10])
            T = -vfb / ea if abs(ea) > 0 else 0j
            mag = abs(T)
            ph = math.degrees(cmath.phase(T))
            out.append((freq, mag, 20 * math.log10(mag) if mag else -999, ph))
    return out


def crossover(series):
    # find last crossing of |T|=1 going downward, interpolate log magnitude
    for i in range(1, len(series)):
        f0, m0, db0, p0 = series[i - 1]
        f1, m1, db1, p1 = series[i]
        if db0 >= 0 and db1 < 0:
            a = db0 / (db0 - db1)
            fc = math.exp(math.log(f0) + a * (math.log(f1) - math.log(f0)))
            pm = 180.0 + p0 + a * (p1 - p0)
            return fc, pm, db0
    return None


def main():
    ls = parse_paired_csv(os.path.join(RES, 'ldo-load-step.csv'),
                          ['vout', 'vfb', 'vg', 'iload_ctrl', 'vin'])
    tidy = []
    for r in ls:
        iload = r['iload_ctrl'] * 1000.0  # mA (GLOAD = 1 S)
        ir1 = (r['vout'] - r['vfb']) / 16.4e3 * 1000.0  # mA
        tidy.append([r['time'] * 1e6, r['vin'], r['vout'], r['vfb'], r['vg'], iload, iload + ir1])
    write_csv(os.path.join(RES, 'load-step-tidy.csv'),
              ['time_us', 'vin_V', 'vout_V', 'vfb_V', 'vg_V', 'iload_mA', 'ipass_quasiDC_mA'],
              [['%.6f' % v for v in row] for row in tidy])

    m = measure(os.path.join(RES, 'ldo-load-step.log'))
    vpre = m['vout_pre']
    vmin = m['vout_min_drop']
    vheavy = m['vout_heavy']
    vmax = m['vout_max_over']
    vfinal = m['vout_final']
    # recovery: first time after 20us when |vout - vheavy| <= 1 mV and stays within 1 mV to 200u
    recovery_us = None
    for row in tidy:
        t = row[0]
        if 20.0 <= t <= 200.0 and abs(row[2] - vheavy) <= 0.001:
            if all(abs(x[2] - vheavy) <= 0.002 for x in tidy if t <= x[0] <= 200.0):
                recovery_us = t
                break
    # peak time
    tmin = m.get('vout_min_drop_at', 0) * 1e6
    tmax = m.get('vout_max_over_at', 0) * 1e6

    ac_light = ac_loop(os.path.join(RES, 'ac-light.csv'))
    ac_heavy = ac_loop(os.path.join(RES, 'ac-heavy.csv'))
    write_csv(os.path.join(RES, 'ac-loop.csv'),
              ['load_case', 'freq_Hz', 'T_mag', 'T_dB', 'T_phase_deg'],
              [[case, '%.6g' % f, '%.8g' % mag, '%.4f' % db, '%.3f' % ph]
               for case, series in [('1mA', ac_light), ('50mA', ac_heavy)] for f, mag, db, ph in series])
    cl = crossover(ac_light)
    ch = crossover(ac_heavy)

    lines = []
    lines.append('=== LDO regulation loop / ngspice numerical report ===')
    lines.append('Model: LEVEL=1 PMOS (VTO=-0.7 KP=1m PHI=0.7 LAMBDA=0.02, W=100u L=1u); '
                 'EA A0=100, VBIAS=4.15V, Rea=10k, Cgate=600p; '
                 'R1=16.4k, R2=10k, Cout=4.7u, ESR=0.2ohm; Vin=5.0V, Vref=1.25V, TEMP=27C')
    lines.append('')
    lines.append('--- 1) Load step 1 mA -> 50 mA (t=20us), release at t=220us ---')
    lines.append('Vout(1mA)        = %.6f V, Vfb = %.6f V, Vfb-Vref = %+.6f mV, Vg = %.6f V'
                 % (vpre, m['vfb_pre'], (m['vfb_pre'] - 1.25) * 1000, m['vg_pre']))
    lines.append('Vout_min         = %.6f V at %.3f us (droop %.3f mV / %.4f%%)'
                 % (vmin, tmin, (vpre - vmin) * 1000, (vpre - vmin) / vpre * 100))
    lines.append('Vout(50mA,200us) = %.6f V, Vfb = %.6f V, Vfb-Vref = %+.6f mV, Vg = %.6f V'
                 % (vheavy, m['vfb_heavy'], (m['vfb_heavy'] - 1.25) * 1000, m['vg_heavy']))
    lines.append('load regulation  = %.3f mV (%.4f%% of 1mA value)'
                 % ((vheavy - vpre) * 1000, (vheavy - vpre) / vpre * 100))
    lines.append('recovery(<=1mV)  = %s us after step (to 50mA steady value)'
                 % ('%.2f' % (recovery_us - 20.0) if recovery_us else 'n/a'))
    lines.append('release overshoot= %.6f V at %.3f us (+%.3f mV above %.6f V final)'
                 % (vmax, tmax, (vmax - vfinal) * 1000, vfinal))
    lines.append('Ipass(quasiDC)   = %.3f mA @1mA load, %.3f mA @50mA load'
                 % (tidy[0][6], tidy[int(200.0 / 0.1)][6] if len(tidy) > 2000 else tidy[-1][6]))
    lines.append('')
    lines.append('--- 2) Line step Vin 4.5 V -> 5.5 V at 10 mA load ---')
    lm = measure(os.path.join(RES, 'ldo-line-step.log'))
    lines.append('Vout(4.5V)       = %.6f V, Vfb-Vref = %+.6f mV'
                 % (lm['vout_pre'], (lm['vfb_pre'] - 1.25) * 1000))
    lines.append('Vout(5.5V)       = %.6f V, Vfb-Vref = %+.6f mV, Vg = %.6f V'
                 % (lm['vout_post'], (lm['vfb_post'] - 1.25) * 1000, lm['vg_post']))
    lines.append('line regulation  = %.3f mV for 1.000 V Vin step (%.4f mV/V, %.4f%%/V)'
                 % ((lm['vout_post'] - lm['vout_pre']) * 1000,
                    (lm['vout_post'] - lm['vout_pre']) * 1000,
                    (lm['vout_post'] - lm['vout_pre']) / lm['vout_pre'] * 100))
    lines.append('line transient   = peak %.6f V at %.3f us (+%.3f mV)'
                 % (lm['vout_max_line'], lm['vout_max_line_at'] * 1e6,
                    (lm['vout_max_line'] - lm['vout_pre']) * 1000))
    lines.append('')
    lines.append('--- 3) AC loop gain (series injection at EA input, T = -v(vfb)/v(ea_in)) ---')
    lines.append('1 mA  load: DC gain %.2f dB (%.1f), fc = %s, PM = %s'
                 % (ac_light[0][2], ac_light[0][1],
                    '%.2f Hz' % cl[0] if cl else 'n/a',
                    '%.2f deg' % cl[1] if cl else 'n/a'))
    lines.append('50 mA load: DC gain %.2f dB (%.1f), fc = %s, PM = %s'
                 % (ac_heavy[0][2], ac_heavy[0][1],
                    '%.2f Hz' % ch[0] if ch else 'n/a',
                    '%.2f deg' % ch[1] if ch else 'n/a'))
    lines.append('EA pole f_ea = 1/(2*pi*10k*600p) = %.2f kHz; '
                 'ESR zero f_z = 1/(2*pi*0.2*4.7u) = %.2f kHz'
                 % (1 / (2 * math.pi * 10e3 * 600e-12) / 1e3,
                    1 / (2 * math.pi * 0.2 * 4.7e-6) / 1e3))
    lines.append('output pole estimate f_pout = 1/(2*pi*(rds||(R1+R2))*Cout)')
    for iload, gm, rds in [(0.001, 0.014142, 50000.0), (0.01, 0.044721, 5000.0), (0.05, 0.1, 1000.0)]:
        r_eff = 1.0 / (1.0 / rds + 1.0 / 26400.0)
        lines.append('  Iload=%5.1f mA: gm=%.4f S, rds=%.0f ohm, R_eff=%.1f ohm, f_pout=%.2f Hz'
                     % (iload * 1000, gm, rds, r_eff, 1 / (2 * math.pi * r_eff * 4.7e-6)))
    text = '\n'.join(lines) + '\n'
    with open(os.path.join(RES, 'run1.log'), 'w') as f:
        f.write(text)
    print(text)
    write_csv(os.path.join(RES, 'metrics.csv'),
              ['metric', 'value', 'unit'],
              [
                  ['vout_1mA', '%.6f' % vpre, 'V'],
                  ['vout_min_droop', '%.6f' % vmin, 'V'],
                  ['droop', '%.3f' % ((vpre - vmin) * 1000), 'mV'],
                  ['droop_pct', '%.4f' % ((vpre - vmin) / vpre * 100), '%'],
                  ['trough_time', '%.3f' % tmin, 'us'],
                  ['vout_50mA', '%.6f' % vheavy, 'V'],
                  ['load_regulation', '%.3f' % ((vheavy - vpre) * 1000), 'mV'],
                  ['recovery_1mV', '%.2f' % (recovery_us - 20.0) if recovery_us else 'na', 'us'],
                  ['release_overshoot', '%.3f' % ((vmax - vfinal) * 1000), 'mV'],
                  ['vfb_error_1mA', '%+.6f' % ((m['vfb_pre'] - 1.25) * 1000), 'mV'],
                  ['vfb_error_50mA', '%+.6f' % ((m['vfb_heavy'] - 1.25) * 1000), 'mV'],
                  ['line_regulation_4p5_to_5p5', '%.3f' % ((lm['vout_post'] - lm['vout_pre']) * 1000), 'mV'],
                  ['line_peak_overshoot', '%.3f' % ((lm['vout_max_line'] - lm['vout_pre']) * 1000), 'mV'],
                  ['fc_1mA', '%.2f' % cl[0] if cl else 'na', 'Hz'],
                  ['pm_1mA', '%.2f' % cl[1] if cl else 'na', 'deg'],
                  ['dc_loop_1mA', '%.2f' % ac_light[0][2], 'dB'],
                  ['fc_50mA', '%.2f' % ch[0] if ch else 'na', 'Hz'],
                  ['pm_50mA', '%.2f' % ch[1] if ch else 'na', 'deg'],
                  ['dc_loop_50mA', '%.2f' % ac_heavy[0][2], 'dB'],
              ])


if __name__ == '__main__':
    main()
