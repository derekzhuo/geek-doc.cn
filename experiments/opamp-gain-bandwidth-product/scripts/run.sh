#!/usr/bin/env bash
# CB030: opamp gain-bandwidth product (GBW), closed-loop gain vs bandwidth (ngspice-47)
# Dominant-pole model: A_OL=100000, Rdom=1k, Cdom=15.9155u -> fp=10Hz, GBW=1MHz
set -euo pipefail
ROOT="$(cd "$(dirname "$0")/.." && pwd)"
OUT="$ROOT/results/run1.log"
TMP="$(mktemp -d)"
trap 'rm -rf "$TMP"' EXIT

mkdir -p "$ROOT/results"
{
  echo "COMMAND: bash scripts/run.sh"
  echo "===== ENVIRONMENT ====="
  date -u '+UTC %Y-%m-%dT%H:%M:%SZ'
  echo "******"
  ngspice -v | head -3
  echo "MODEL A_OL=100000 Rdom=1k Cdom=15.9155u -> fp=10.000Hz GBW=1.000MHz"
  echo "===== MATRIX (4 closed-loop gains + 1 low-AOL boundary) ====="
} > "$OUT"

python3 - "$TMP" "$OUT" <<'PY'
import math, os, subprocess, sys
tmp, out = sys.argv[1], sys.argv[2]
AOL = 100000.0
RDOM = 1000.0
CDOM = 15.9155e-6
FP = 1.0 / (2 * math.pi * RDOM * CDOM)
GBW = AOL * FP

def feedback(g):
    if g == 1:
        return "Rg inn out 1G\n"
    rf = (g - 1) * 10000.0
    return "Rf out inn %g\nRg inn 0 10k\n" % rf

def run_ac(tag, g, aol):
    net = os.path.join(tmp, tag + "_ac.sp")
    dat = os.path.join(tmp, tag + "_ac.dat")
    with open(net, "w") as f:
        f.write("* CB030 GBW AC case %s\n" % tag)
        f.write("Vin inp 0 DC 0 AC 1\n")
        f.write("E1 eout 0 inp inn %g\n" % aol)
        f.write("Rdom eout out %g\n" % RDOM)
        f.write("Cdom out 0 %g\n" % CDOM)
        f.write(feedback(g))
        f.write(".ac dec 20 0.1 10Meg\n")
        f.write(".control\nrun\nwrdata %s frequency vdb(out)\n.endc\n.end\n" % dat)
    subprocess.run(["ngspice", "-b", net], capture_output=True, text=True, check=True)
    rows = []
    with open(dat) as f:
        for line in f:
            p = line.split()
            if len(p) >= 5:
                try: rows.append((float(p[0]), float(p[-1])))
                except ValueError: pass
    dc_db = rows[0][1]
    target = dc_db - 3.0102999566
    bw = None
    for (f0, d0), (f1, d1) in zip(rows, rows[1:]):
        if d0 >= target >= d1:
            # log-frequency linear interpolation in dB
            frac = (d0 - target) / (d0 - d1)
            bw = f0 * (f1 / f0) ** frac
            break
    return 10 ** (dc_db / 20), bw

def run_tr(tag, g, aol, amp_in, tstep, tstop):
    net = os.path.join(tmp, tag + "_tr.sp")
    dat = os.path.join(tmp, tag + "_tr.dat")
    with open(net, "w") as f:
        f.write("* CB030 GBW transient case %s\n" % tag)
        f.write("Vin inp 0 PULSE(0 %g 0 1n 1n %g %g)\n" % (amp_in, tstop * 0.6, tstop * 1.2))
        f.write("E1 eout 0 inp inn %g\n" % aol)
        f.write("Rdom eout out %g\n" % RDOM)
        f.write("Cdom out 0 %g\n" % CDOM)
        f.write(feedback(g))
        f.write(".tran %g %g uic\n" % (tstep, tstop))
        f.write(".control\nrun\nwrdata %s V(inp) V(out)\n.endc\n.end\n" % dat)
    subprocess.run(["ngspice", "-b", net], capture_output=True, text=True, check=True)
    rows = []
    with open(dat) as f:
        for line in f:
            p = line.split()
            if len(p) >= 4:
                try: rows.append((float(p[0]), float(p[3])))
                except ValueError: pass
    amp = max(v for _, v in rows)
    tlo = thi = None
    for t, v in rows:
        if tlo is None and v >= 0.1 * amp: tlo = t
        if tlo is not None and thi is None and v >= 0.9 * amp: thi = t
    return amp, (thi - tlo) if (tlo is not None and thi is not None) else None

cases = [
    ("g1", 1, AOL, 0.01, 10e-9, 4e-6),
    ("g2", 2, AOL, 0.005, 10e-9, 8e-6),
    ("g10", 10, AOL, 0.001, 20e-9, 40e-6),
    ("g100", 100, AOL, 0.0001, 200e-9, 400e-6),
]
with open(out, "a") as f:
    f.write("fp=%.4f Hz GBW=%.4f Hz\n" % (FP, GBW))
for tag, g, aol, ain, tstep, tstop in cases:
    dc_gain, bw = run_ac(tag, g, aol)
    vfin, tr = run_tr(tag, g, aol, ain, tstep, tstop)
    with open(out, "a") as f:
        f.write("SIM tag=%s G_ideal=%d A_OL=%g DC_gain=%.4f BW_kHz=%.4f GBW_meas_MHz=%.5f tr10_90_us=%.5f tr_x_BW=%.5f Vfinal=%.6f\n" %
                (tag, g, aol, dc_gain, bw / 1e3, dc_gain * bw / 1e6, tr * 1e6 if tr else -1,
                 (tr * bw) if tr else -1, vfin))

# Boundary: low open-loop gain -> AOL*beta not >> 1
dc_gain, bw = run_ac("g100_lowaol", 100, 1000.0)
with open(out, "a") as f:
    f.write("SIM tag=g100_lowaol G_ideal=100 A_OL=1000 DC_gain=%.4f BW_kHz=%.4f GBW_meas_MHz=%.5f\n" %
            (dc_gain, bw / 1e3, dc_gain * bw / 1e6))
PY
echo "RUN_DONE" >> "$OUT"
