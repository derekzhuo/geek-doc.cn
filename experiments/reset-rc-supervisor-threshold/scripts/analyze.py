import os, subprocess, sys
tmp, out = sys.argv[1], sys.argv[2]

NET = """* CB035 reset case {tag}
Vcc vcc 0 PWL({pwl})
Rrc vcc rr 10k
Crc rr 0 100n
Bup up 0 V = 0.5*(1+tanh((V(vcc)-2.93)/0.02))
Bok ok 0 V = 0.5*(1+tanh((V(vcc)-2.8)/0.02))
Bdel 0 td I = 0.2u*V(up)*(0.5*(1-tanh((V(td)-1.02)/0.02))) - 200u*V(td)*(1-V(ok))
Ctd td 0 1n
Brst rs 0 V = V(vcc)*0.5*(1+tanh((V(td)-1.0)/0.05))
.tran {tr}
.control
run
wrdata {dat} V(vcc) V(rr) V(rs) V(td)
.endc
.end
"""

def emit(line):
    with open(out, "a") as f:
        f.write(line + "\n")

def run(tag, pwl, tstop, tstep, tstart=None, tmax=None):
    net = os.path.join(tmp, tag + ".sp")
    dat = os.path.join(tmp, tag + ".dat")
    tr = f"{tstep} {tstop}"
    if tstart is not None:
        tr += f" {tstart}"
    if tmax is not None:
        tr += f" {tmax}"
    with open(net, "w") as f:
        f.write(NET.format(tag=tag, pwl=pwl, tr=tr, dat=dat))
    subprocess.run(["ngspice", "-b", net], capture_output=True, text=True, check=True)
    rows = []
    with open(dat) as f:
        for line in f:
            p = line.split()
            if len(p) >= 8:
                try:
                    rows.append((float(p[0]), float(p[1]), float(p[3]), float(p[5])))
                except ValueError:
                    pass
    return rows

def firstgt(rows, idx, lvl):
    for r in rows:
        if r[idx] > lvl:
            return r
    return None

def low_span(rows, t0):
    low = [r[0] for r in rows if r[3] < 0.5]
    if not low:
        return 0.0, 0.0, 0.0
    first_us = (min(low) - t0) * 1e6
    dur_ms = (max(low) - min(low)) * 1e3
    rel_ms = max(low) * 1e3
    return first_us, dur_ms, rel_ms

# s1: slow ramp 0 -> 3.3 V in 10 ms
rows = run("s1_slow", "0 0 10m 3.3 16m 3.3", "16m", "1u")
a = firstgt(rows, 2, 2.0)
b = firstgt(rows, 2, 2.31)
c = firstgt(rows, 3, 1.65)
emit(f"SIM tag=s1_slow_ramp10ms t_rc_2.00V_ms={a[0]*1e3:.3f} vcc_rc_2.00V={a[1]:.3f}"
     f" t_rc_2.31V_ms={b[0]*1e3:.3f} vcc_rc_2.31V={b[1]:.3f}"
     f" t_sup_rel_ms={c[0]*1e3:.3f} vcc_sup_rel_V={c[1]:.3f}")

emit("===== BROWN / GLITCH AT T=20ms =====")
rows = run("s2_brown", "0 0 0.2m 3.3 20m 3.3 20.01m 2.6 20.21m 2.6 20.22m 3.3 30m 3.3", "30m", "0.5u")
win = [r for r in rows if 19.99e-3 <= r[0] <= 30e-3]
rr_min = min(r[2] for r in win)
f_us, dur, rel = low_span(win, 20e-3)
emit(f"SIM tag=s2_brown_200us rc_min_V={rr_min:.4f} rc_drop_V={3.3-rr_min:.4f}"
     f" sup_first_low_us={f_us:.2f} sup_low_dur_ms={dur:.3f} sup_release_ms={rel:.3f}")

rows = run("s3_glitch", "0 0 0.2m 3.3 20m 3.3 20.001m 2.4 20.006m 2.4 20.007m 3.3 26m 3.3", "26m", "0.05u", "19.95m", "0.2u")
win = [r for r in rows if 19.95e-3 <= r[0] <= 26e-3]
rr_min = min(r[2] for r in win)
f_us, dur, rel = low_span(win, 20e-3)
emit(f"SIM tag=s3_glitch_5us rc_min_V={rr_min:.4f} rc_drop_V={3.3-rr_min:.4f}"
     f" sup_first_low_us={f_us:.2f} sup_low_dur_ms={dur:.3f} sup_release_ms={rel:.3f}")

emit("===== RAMP SLOPE SWEEP 0 -> 3.3 V =====")
for tramp in (1e-3, 10e-3, 100e-3):
    tstop = tramp + 8e-3
    tstep = max(1e-6, tramp / 2000)
    tag = "ramp%03d" % round(tramp * 1e3)
    pwl = f"0 0 {tramp:.6g} 3.3 {tstop:.6g} 3.3"
    rows = run(tag, pwl, f"{tstop:.6g}", f"{tstep:.6g}")
    a = firstgt(rows, 2, 2.0)
    b = firstgt(rows, 2, 2.31)
    c = firstgt(rows, 3, 1.65)
    ms = tramp * 1e3
    emit(f"SIM tag=ramp_{ms:.0f}ms t_rc_2.00V_ms={a[0]*1e3:.3f} vcc_rc_2.00V={a[1]:.3f}"
         f" t_rc_2.31V_ms={b[0]*1e3:.3f} vcc_rc_2.31V={b[1]:.3f}"
         f" t_sup_rel_ms={c[0]*1e3:.3f} vcc_sup_rel_V={c[1]:.3f}")
