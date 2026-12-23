#!/usr/bin/env bash
set -euo pipefail
ROOT="$(cd "$(dirname "$0")/.." && pwd)"
OUT="$ROOT/results/run1.log"
TMP="$(mktemp -d /tmp/i2c-pullup.XXXXXX)"
trap 'rm -rf "$TMP"' EXIT
{
  echo "COMMAND: bash scripts/run.sh"
  echo "===== ENVIRONMENT ====="
  echo "UTC $(date -u '+%Y-%m-%dT%H:%M:%SZ')"
  ngspice -v | head -2
  echo "VDD=3.3V VOL_MAX=0.4V IOL_MAX=3mA Rsink=133.333ohm (linear sink model: 0.4V@3mA)"
  echo "tr definition: 0.3VDD(0.99V) -> 0.7VDD(2.31V), per UM10204 0.8473*Rp*Cb"
  echo "===== MATRIX ====="
} > "$OUT"
for rp in 1000 2200 4700; do
  for cb in 100p 400p; do
    sp="$TMP/rp${rp}_${cb}.sp"
    dat="$TMP/rp${rp}_${cb}.dat"
    cat > "$sp" <<EON
I2C Rp=${rp} Cb=${cb}
VDD vdd 0 DC 3.3
Rp vdd sda ${rp}
Cb sda 0 ${cb}
Rsink low 0 133.333
S1 sda low gate 0 SMOD
.model SMOD SW(Ron=0.001 Roff=1e9 Vt=0.5 Vh=0.1)
Vgate gate 0 PULSE(0 1 0 1n 1n 10u 20u)
.tran 0.2n 20u
.control
run
wrdata ${dat} V(sda)
.endc
.end
EON
    ngspice -b "$sp" > "$TMP/sp.log" 2>&1
    python3 - "$dat" "$rp" "$cb" >> "$OUT" <<'EOP'
import sys
dat,rp,cb=sys.argv[1],int(sys.argv[2]),sys.argv[3]
rows=[]
for l in open(dat):
    p=l.split()
    if len(p)>=2: rows.append((float(p[0]),float(p[1])))
vol=max(v for t,v in rows if 5e-6<=t<=9.9e-6)
iol=(3.3-vol)/rp
t30=t70=None
for t,v in rows:
    if t<10e-6: continue
    if t30 is None and v>=0.99: t30=t
    if t70 is None and v>=2.31: t70=t
tr=(t70-t30)*1e9 if t30 and t70 else -1
theory=0.8473*rp*(100e-12 if cb=='100p' else 400e-12)*1e9
print(f"SIM rp={rp} cb={cb} vol={vol:.6f} iol_ua={iol*1e6:.2f} tr_ns={tr:.2f} theory_tr_ns={theory:.2f} tr_limit_sm=1000 tr_limit_fm=300")
EOP
  done
done
{
  echo "===== BOUNDS (VDD=3.3V, VOL_MAX=0.4V, IOL_MAX=3mA) ====="
  echo "RP_MIN_OHM=$(( (3300-400)/3 ))  # (3.3-0.4)/0.003 = 966.67 ohm"
  python3 - <<'EOP'
for cb_pf,cb in [(100,100e-12),(400,400e-12)]:
    for mode,lim in [('Sm',1000e-9),('Fm',300e-9),('Fm+',120e-9)]:
        print(f"RP_MAX cb={cb_pf}pF mode={mode} tr_limit_ns={lim*1e9:.0f} rp_max_ohm={lim/(0.8473*cb):.1f}")
EOP
} >> "$OUT"
echo "RUN_DONE" >> "$OUT"
