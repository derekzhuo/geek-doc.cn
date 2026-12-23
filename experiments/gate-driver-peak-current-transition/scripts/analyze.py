import os, subprocess, sys
tmp, out = sys.argv[1], sys.argv[2]

NET = """* CB041 gate drive {tag}
Vdrive drv 0 DC 10
Bdrv 0 g I = min((V(drv)-V(g))/{rtot}, {ilim})
Cg g 0 {cg:.6g}
.tran 0.02n 150n uic
.control
run
wrdata {dat} V(drv) V(g)
.endc
.end
"""

def emit(line):
    with open(out, "a") as f:
        f.write(line + "\n")

def run(tag, rtot, ilim, cg):
    net = os.path.join(tmp, tag + ".sp")
    dat = os.path.join(tmp, tag + ".dat")
    with open(net, "w") as f:
        f.write(NET.format(tag=tag, rtot=rtot, ilim=ilim, cg=cg, dat=dat))
    subprocess.run(["ngspice", "-b", net], capture_output=True, text=True, check=True)
    rows = []
    with open(dat) as f:
        for line in f:
            p = line.split()
            if len(p) >= 4:
                try:
                    rows.append((float(p[0]), float(p[3])))
                except ValueError:
                    pass
    return rows

def tcross(rows, lvl):
    prev = rows[0]
    for r in rows:
        if r[1] >= lvl:
            if prev[1] == r[1]:
                return r[0]
            f = (lvl - prev[1]) / (r[1] - prev[1])
            return prev[0] + f * (r[0] - prev[0])
        prev = r
    return float("nan")

cg = 2.5e-9
for rtot in (2.0, 5.0, 10.0):
    for ilim in (100.0, 0.5):
        tag = "r%g_i%s" % (rtot, "inf" if ilim > 50 else "lim")
        rows = run(tag, rtot, ilim, cg)
        ipk = max(min((10.0 - r[1]) / rtot, ilim) for r in rows)
        t3 = tcross(rows, 3.0)
        t9 = tcross(rows, 9.0)
        emit("SIM tag=%s Rtot_ohm=%g Ilim=%s Ipeak_A=%.3f t3_ns=%.3f t9_ns=%.3f" %
             (tag, rtot, ("inf" if ilim > 50 else "0.5A"), ipk, t3 * 1e9, t9 * 1e9))
