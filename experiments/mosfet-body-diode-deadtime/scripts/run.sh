#!/usr/bin/env bash
# CB038: half-bridge deadtime body-diode freewheeling and shoot-through (ngspice-47)
# Vbus=12V, L=100uH, R=2ohm, fsw=50kHz, gate edge=50ns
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
  echo "Vbus=12V L=100uH R=2ohm fsw=50kHz(Vgh=22V Vgl=10V) gate_edge=50ns NMOS VTO=2V"
  echo "Body diodes: Dhs sw->vbus, Dls gnd->sw, Is=1e-7 N=1.1 Rs=0.05"
  echo "===== MATRIX (5 deadtime settings) ====="
} > "$OUT"

python3 - "$TMP" "$OUT" <<'PY'
import os, subprocess, sys
tmp, out = sys.argv[1], sys.argv[2]
VHI, VLO, VTO, TEDGE, PER, HALF = 22.0, 10.0, 2.0, 50e-9, 20e-6, 10e-6

def fmt(v):
    for s, d in (("u", 1e-6), ("n", 1e-9)):
        if abs(v / d - round(v / d)) < 1e-6:
            return "%g%s" % (round(v / d), s)
    return "%g" % v

def run_case(tag, td):
    net = os.path.join(tmp, tag + ".sp")
    dat = os.path.join(tmp, tag + ".dat")
    gh_delay = td / 2
    gl_delay = HALF + td / 2
    width = HALF - td
    with open(net, "w") as f:
        f.write("* CB038 half-bridge deadtime case %s\n" % tag)
        f.write("Vbus vbus 0 DC 12\n")
        f.write("Mhs vbus gh sw sw NMOD L=1u W=1\n")
        f.write("Mls sw gl 0 0 NMOD L=1u W=1\n")
        f.write(".model NMOD NMOS (VTO=2 KP=0.5 RD=0.05 RS=0.05)\n")
        f.write("Dhs sw vbus DMOD\nDls 0 sw DMOD\n")
        f.write(".model DMOD D(Is=1e-7 N=1.1 Rs=0.05)\n")
        f.write("L1 sw lx 100u\nR1 lx 0 2\n")
        f.write("Vgh gh 0 PULSE(0 %g %s %s %s %s %s)\n" % (VHI, fmt(gh_delay), fmt(TEDGE), fmt(TEDGE), fmt(width), fmt(PER)))
        f.write("Vgl gl 0 PULSE(0 %g %s %s %s %s %s)\n" % (VLO, fmt(gl_delay), fmt(TEDGE), fmt(TEDGE), fmt(width), fmt(PER)))
        f.write(".tran 10n 60u uic\n")
        f.write(".control\nrun\nwrdata %s V(gh) V(gl) V(sw) I(Vbus)\n.endc\n.end\n" % dat)
    subprocess.run(["ngspice", "-b", net], capture_output=True, text=True, check=True)
    rows = []
    with open(dat) as f:
        for line in f:
            p = line.split()
            if len(p) >= 8:
                try: rows.append((float(p[0]), float(p[1]), float(p[3]), float(p[5]), float(p[7])))
                except ValueError: pass
    win = [r for r in rows if 20e-6 <= r[0] <= 60e-6]
    dt = 10e-9
    t_period = 2 * PER
    n_per = len(win)
    ls_cnt = sum(1 for r in win if r[3] < -0.30)
    hs_cnt = sum(1 for r in win if r[3] > 12.30)
    both_cnt = sum(1 for r in win if r[1] > VTO and r[2] > VTO)
    ib_min = min(r[4] for r in win)
    ib_max = max(r[4] for r in win)
    vsw_min = min(r[3] for r in win); vsw_max = max(r[3] for r in win)
    with open(out, "a") as f:
        f.write("SIM tag=%s deadtime_ns=%g Vsw_min=%.4f Vsw_max=%.4f "
                "LS_body_pct=%.2f HS_body_pct=%.2f both_on_pct=%.2f Ibus_peak_A=%.4f\n" %
                (tag, td * 1e9, vsw_min, vsw_max, 100 * ls_cnt / n_per, 100 * hs_cnt / n_per,
                 100 * both_cnt / n_per, -ib_min if ib_min < 0 else ib_max))
    return ls_cnt, both_cnt

for td in (0.0, 100e-9, 300e-9, 1e-6, 3e-6):
    run_case("td%04d" % round(td * 1e9), td)
PY
echo "RUN_DONE" >> "$OUT"
