#!/usr/bin/env bash
# CB039: diode reverse recovery comparison (ngspice-47)
# Forward 5 V via series resistor, reverse -10 V, stray inductance 2 nH, CJO 10 pF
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
  echo "Forward +5V / Reverse -10V pulse, Ls=2nH, diode Is=1e-7 N=1.1 Rs=0.05 CJO=10p, TT in {0,20n,50n}, R1 in {10,20} ohm"
  echo "===== MATRIX (3 TT x 2 forward currents) ====="
} > "$OUT"

python3 - "$TMP" "$OUT" <<'PY'
import os, subprocess, sys
tmp, out = sys.argv[1], sys.argv[2]

def fmt(v):
    if v == 0:
        return "0"
    for s, d in (("u", 1e-6), ("n", 1e-9), ("p", 1e-12)):
        if abs(v / d - round(v / d)) < 1e-6:
            return "%g%s" % (round(v / d), s)
    return "%g" % v

def run_case(tag, tt, r1):
    net = os.path.join(tmp, tag + ".sp")
    dat = os.path.join(tmp, tag + ".dat")
    with open(net, "w") as f:
        f.write("* CB039 reverse recovery case %s\n" % tag)
        f.write("Vs s 0 PULSE(-10 5 10u 5n 5n 9.995u 20u)\n")
        f.write("Ls s a 2n\n")
        f.write("R1 a d %g\n" % r1)
        f.write("D1 d 0 DMOD\n")
        f.write(".model DMOD D(Is=1e-7 N=1.1 Rs=0.05 TT=%s CJO=10p)\n" % fmt(tt))
        f.write(".tran 0.5n 45u uic\n")
        f.write(".control\nrun\nwrdata %s V(s) V(d) I(Vs)\n.endc\n.end\n" % dat)
    subprocess.run(["ngspice", "-b", net], capture_output=True, text=True, check=True)
    rows = []
    with open(dat) as f:
        for line in f:
            p = line.split()
            if len(p) >= 6:
                try:
                    rows.append((float(p[0]), float(p[1]), float(p[3]), -float(p[5])))
                except ValueError:
                    pass
    t0 = 40e-6
    win = [r for r in rows if t0 - 0.2e-6 <= r[0] <= t0 + 0.1e-6]
    before = [r for r in win if r[0] < t0]
    after = [r for r in win if r[0] >= t0]
    if_before = sum(r[3] for r in before[-20:]) / 20
    irev = min(r[3] for r in after)
    irr = abs(irev)
    tzero = None
    for i in range(1, len(after)):
        if after[i - 1][3] > 0 and after[i][3] <= 0:
            tzero = after[i][0]
            break
    t_end = None
    if tzero is not None:
        for r in after:
            if r[0] > tzero and r[3] > -0.1 * irr and abs(r[3]) <= 0.1 * irr:
                t_end = r[0]
                break
    trr = (t_end - tzero) * 1e9 if (tzero and t_end) else float("nan")
    qrr = 0.0
    if tzero is not None:
        prev = None
        for r in after:
            if r[0] >= tzero and (t_end is None or r[0] <= t_end):
                if prev is not None:
                    qrr += abs(r[3]) * (r[0] - prev[0])
                prev = r
    vstress = abs(min(r[2] for r in after))
    e_rec = 10.0 * qrr
    with open(out, "a") as f:
        f.write("SIM tag=%s TT=%s R1=%gohm If_A=%.4f Irr_A=%.4f trr_ns=%.2f Qrr_nC=%.4f Vstress_V=%.3f Erec_nJ=%.3f\n" %
                (tag, fmt(tt), r1, if_before, irr, trr, qrr * 1e9, vstress, e_rec * 1e9))

for tt in (0.0, 20e-9, 50e-9):
    for r1 in (20, 10):
        run_case("tt%03d_r%03d" % (round(tt * 1e9), r1), tt, r1)
PY
echo "RUN_DONE" >> "$OUT"
