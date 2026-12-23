#!/usr/bin/env bash
# CB042: high-side NMOS bootstrap capacitor charging and droop (ngspice-47)
# Vcc=Vbus=12V, fsw=50kHz, deadtime=200ns, driver equivalent current 5.2mA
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
  echo "Vcc=Vbus=12V fsw=50kHz(T=20us) deadtime=200ns driver_load=5.2mA Cboot in {10n,100n,1u} duty in {0.5,0.9}"
  echo "Dboot: Is=1e-7 N=1.1 Rs=0.05; NMOS: VTO=2 KP=0.5 RD=RS=0.05; gate drive limited by Vboot with 6V UVLO"
  echo "===== MATRIX (3 Cboot x 2 high-side duty) ====="
} > "$OUT"

python3 - "$TMP" "$OUT" <<'PY'
import os, subprocess, sys
tmp, out = sys.argv[1], sys.argv[2]

def fmt(v):
    if v == 0:
        return "0"
    for s, d in (("u", 1e-6), ("n", 1e-9)):
        if abs(v / d - round(v / d)) < 1e-6:
            return "%g%s" % (round(v / d), s)
    return "%g" % v

def run_case(tag, cb, duty):
    net = os.path.join(tmp, tag + ".sp")
    dat = os.path.join(tmp, tag + ".dat")
    per = 20e-6
    tdead = 200e-9
    low_w = per * (1.0 - duty) - tdead
    high_delay = per * (1.0 - duty)
    high_w = per * duty - tdead
    with open(net, "w") as f:
        f.write("* CB042 bootstrap case %s\n" % tag)
        f.write("Vcc vcc 0 DC 12\n")
        f.write("Vbus vbus 0 DC 12\n")
        f.write("Dboot vcc vb DBOT\n")
        f.write(".model DBOT D(Is=1e-7 N=1.1 Rs=0.05)\n")
        f.write("Cboot vb sw %s\n" % fmt(cb))
        f.write("Bload vb sw I = 5.2m*V(ctrl)\n")
        f.write("Mhs vbus gh sw sw NMOD L=1u W=1\n")
        f.write("Mls sw gl 0 0 NMOD L=1u W=1\n")
        f.write(".model NMOD NMOS (VTO=2 KP=0.5 RD=0.05 RS=0.05)\n")
        f.write("Vgl gl 0 PULSE(0 10 0 100n 100n %s %s)\n" % (fmt(low_w), fmt(per)))
        f.write("Vctrl ctrl 0 PULSE(0 1 %s 100n 100n %s %s)\n" % (fmt(high_delay), fmt(high_w), fmt(per)))
        f.write("Bgh gh sw V = V(vb,sw)*V(ctrl)*0.5*(1+tanh((V(vb,sw)-6)/0.2))\n")
        f.write(".tran 20n 100u uic\n")
        f.write(".control\nrun\nwrdata %s V(sw) V(vb) V(gl) V(gh)\n.endc\n.end\n" % dat)
    subprocess.run(["ngspice", "-b", net], capture_output=True, text=True, check=True)
    rows = []
    with open(dat) as f:
        for line in f:
            p = line.split()
            if len(p) >= 8:
                try:
                    rows.append((float(p[0]), float(p[1]), float(p[3]), float(p[5]), float(p[7])))
                except ValueError:
                    pass
    win = [r for r in rows if 60e-6 <= r[0] <= 100e-6]
    vc = [r[2] - r[1] for r in win]
    vc_min = min(vc)
    vc_max = max(vc)
    t_up = None
    for r in rows:
        if r[2] - r[1] > 11.0:
            t_up = r[0]
            break
    vgs_min = min(r[4] - r[1] for r in rows
                  if any(k * per + high_delay + 150e-9 <= r[0] <= k * per + high_delay + high_w - 50e-9 for k in (3, 4)))
    with open(out, "a") as f:
        f.write("SIM tag=%s Cb=%s duty=%.2f Vc_min_V=%.3f Vc_max_V=%.3f droop_V=%.3f vgs_min_V=%.3f t_up_us=%.2f\n" %
                (tag, fmt(cb), duty, vc_min, vc_max, vc_max - vc_min, vgs_min, (t_up or 0) * 1e6))

for cb in (10e-9, 100e-9, 1e-6):
    for duty in (0.5, 0.9):
        run_case("cb%03dn_d%03d" % (round(cb * 1e9), round(duty * 100)), cb, duty)
PY
echo "RUN_DONE" >> "$OUT"
