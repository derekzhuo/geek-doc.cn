#!/usr/bin/env bash
# CB031: opamp slew rate, large-signal step and sine distortion (ngspice-47)
# Behavioral model: A_OL=46774, current-limited output Imax=1mA, Vtr=10mV, Cdom=1nF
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
  echo "MODEL A_OL=46774 Imax=1mA Vtr=10mV Cdom=1nF (ideal SR=Imax/Cdom=1.000 V/us), unity-gain buffer"
  echo "===== MATRIX (6 steps + 3 sines + 1 load comparison) ====="
} > "$OUT"

python3 - "$TMP" "$OUT" <<'PY'
import math, os, subprocess, sys
tmp, out = sys.argv[1], sys.argv[2]
AOL = 46774.0
IMAX = 1e-3
VTR = 0.01
CDOM = 1e-9
RLOAD = 10000.0

def run_case(tag, deck, tstep, tstop, dat):
    net = os.path.join(tmp, tag + ".sp")
    with open(net, "w") as f:
        f.write("* CB031 opamp slew rate case %s\n" % tag)
        f.write(deck)
        f.write(".tran %s %s uic\n" % (tstep, tstop))
        f.write(".control\nrun\nwrdata %s V(inp) V(out)\n.endc\n.end\n" % dat)
    res = subprocess.run(["ngspice", "-b", net], capture_output=True, text=True, check=True)
    rows = []
    with open(dat) as f:
        for line in f:
            p = line.split()
            if len(p) >= 4:
                try: rows.append((float(p[0]), float(p[1]), float(p[3])))
                except ValueError: pass
    if len(rows) < 10:
        raise RuntimeError("too few rows for %s: %s" % (tag, res.stdout[-400:]))
    return rows

def tr10_90(rows, amp):
    lo, hi = 0.1 * amp, 0.9 * amp
    tlo = thi = None
    for t, vi, vo in rows:
        if tlo is None and vo >= lo: tlo = t
        if tlo is not None and thi is None and vo >= hi: thi = t
    return (thi - tlo) if (tlo is not None and thi is not None) else None

def max_slew(rows, t0, t1):
    sr = 0.0; tsr = 0.0
    for (t0_, _, v0), (t1_, _, v1) in zip(rows, rows[1:]):
        if t0 <= t0_ <= t1:
            s = (v1 - v0) / (t1_ - t0_)
            if s > sr: sr, tsr = s, t0_
    return sr, tsr

def deck_step(amp, rload):
    return ("Vin inp 0 PULSE(0 %g 0 1n 1n 30u 60u)\n" % amp +
            "E1 eout 0 inp out %g\n" % AOL +
            "B1 out 0 I=-%g*tanh((V(eout)-V(out))/%g)\n" % (IMAX, VTR) +
            "Cdom out 0 %g\n" % CDOM +
            "Rload out 0 %g\n" % rload)

with open(out, "a") as f:
    f.write("--- STEP RESPONSE (unity-gain buffer, 0 -> Amp) ---\n")
for amp, tstop, tstep in [(0.01, 2e-7, 0.05e-9), (0.1, 1e-6, 0.2e-9), (0.5, 2e-6, 0.2e-9),
                          (1.0, 3e-6, 0.2e-9), (2.0, 4e-6, 0.2e-9), (3.0, 6e-6, 0.2e-9)]:
    tag = "step_%gV" % amp
    dat = os.path.join(tmp, tag + ".dat")
    rows = run_case(tag, deck_step(amp, RLOAD), "%g" % tstep, "%g" % tstop, dat)
    tr = tr10_90(rows, amp)
    sr, tsr = max_slew(rows, 20e-9 if amp >= 0.1 else 2e-9, tstop * 0.75)
    vfin = rows[-1][2]
    with open(out, "a") as f:
        f.write("SIM tag=%s type=step amp=%.3fV Rload=10k t10_90_ns=%.3f SR_max_Vus=%.5f t_SR_ns=%.1f Vfinal=%.6f\n" %
                (tag, amp, tr * 1e9 if tr else -1, sr / 1e6, tsr * 1e9, vfin))

with open(out, "a") as f:
    f.write("--- SINE RESPONSE (f=100kHz, unity-gain buffer) ---\n")
freq = 100e3
for vpk in (0.2, 1.0, 3.0):
    tag = "sine_%gV" % vpk
    dat = os.path.join(tmp, tag + ".dat")
    deck = ("Vin inp 0 SIN(0 %g %g)\n" % (vpk, freq) +
            "E1 eout 0 inp out %g\n" % AOL +
            "B1 out 0 I=-%g*tanh((V(eout)-V(out))/%g)\n" % (IMAX, VTR) +
            "Cdom out 0 %g\n" % CDOM +
            "Rload out 0 %g\n" % RLOAD)
    rows = run_case(tag, deck, "2n", "30u", dat)
    win = [r for r in rows if 20e-6 <= r[0] <= 30e-6]
    vmax = max(r[2] for r in win); vmin = min(r[2] for r in win)
    vout_pk = (vmax - vmin) / 2.0
    # max absolute slew rate in steady window
    srp = 0.0; srn = 0.0
    for (t0_, _, v0), (t1_, _, v1) in zip(win, win[1:]):
        s = (v1 - v0) / (t1_ - t0_)
        if s > srp: srp = s
        if s < srn: srn = s
    sr_limit = 2 * math.pi * freq * vpk / 1e6
    with open(out, "a") as f:
        f.write("SIM tag=%s type=sine f=100kHz Vpk_in=%.3fV Vpk_out=%.5fV amp_err_pct=%.3f SR_pos_Vus=%.5f SR_neg_Vus=%.5f SR_needed_Vus=%.5f\n" %
                (tag, vpk, vout_pk, 100.0 * (vout_pk - vpk) / vpk, srp / 1e6, -srn / 1e6, sr_limit))

with open(out, "a") as f:
    f.write("--- LOAD DEPENDENCE (0 -> 3V step) ---\n")
for rload in (10000.0, 5000.0, 1000.0):
    tag = "load_%gohm" % rload
    dat = os.path.join(tmp, tag + ".dat")
    rows = run_case(tag, deck_step(3.0, rload), "0.2n", "6u", dat)
    tr = tr10_90(rows, 3.0)
    sr, tsr = max_slew(rows, 20e-9, 4.5e-6)
    with open(out, "a") as f:
        f.write("SIM tag=%s type=load amp=3.000V Rload=%gohm t10_90_ns=%.3f SR_max_Vus=%.5f Vfinal=%.6f\n" %
                (tag, rload, tr * 1e9 if tr else -1, sr / 1e6, rows[-1][2]))

with open(out, "a") as f:
    f.write("CHECK ideal_SR_Vus=%.5f sine_limit_at_100kHz_1Vpk=%.5f\n" %
           (IMAX / CDOM / 1e6, 2 * math.pi * freq * 1.0 / 1e6))
PY
echo "RUN_DONE" >> "$OUT"
