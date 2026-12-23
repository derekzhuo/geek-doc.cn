#!/usr/bin/env bash
# CB021: 串联肖特基二极管 vs P-MOS 防反接（ngspice-47）
set -euo pipefail

ROOT="$(cd "$(dirname "$0")/.." && pwd)"
OUT="$ROOT/results/run1.log"
TMP="$(mktemp -d /tmp/cb021-rev.XXXXXX)"
trap 'rm -rf "$TMP"' EXIT

{
  echo "COMMAND: bash scripts/run.sh"
  echo "===== ENVIRONMENT ====="
  echo "UTC $(date -u '+%Y-%m-%dT%H:%M:%SZ')"
  ngspice -v | head -2
  echo "Vbat=+12V (normal) or -12V (reversed), Rload=12ohm(~1A) or 6ohm(~2A)"
  echo "Schottky model: Is=1e-7 N=1.1 Rs=0.15ohm"
  echo "PMOS model: VTO=-2.5V KP=0.02 RD=0.05ohm RS=0.05ohm; drain=input, source=load, gate=0 via 100k"
  echo "===="
} > "$OUT"

run_case() {
  local tag="$1" scheme="$2" vbat="$3" rload="$4" gate="$5"
  local sp="$TMP/${tag}.sp" dat="$TMP/${tag}.dat"
  local prot
  if [[ "$scheme" == "diode" ]]; then
    prot="D1 in out DMOD
.model DMOD D(Is=1e-7 N=1.1 Rs=0.15)"
  else
    prot="Rg ${gate} 0 100k
M1 in ${gate} out out PMOD L=1u W=1
.model PMOD PMOS (VTO=-2.5 KP=0.02 RD=0.05 RS=0.05)"
  fi
  cat > "$sp" <<EON
* CB021 reverse polarity scenario: ${tag}
Vbat in 0 DC ${vbat}
${prot}
Rload out 0 ${rload}
.op
.control
run
wrdata ${dat} V(in) V(out) V(${gate})
.endc
.end
EON
  ngspice -b "$sp" > "$TMP/${tag}.log" 2>&1
  python3 - "$dat" "$tag" "$scheme" "$vbat" "$rload" "$gate" >> "$OUT" <<'EOP'
import sys
dat, tag, scheme, vbat, rload, gate = sys.argv[1:]
vbat, rload = float(vbat), float(rload)
rows = []
with open(dat) as f:
    for line in f:
        p = line.split()
        if len(p) >= 6:
            try: rows.append((float(p[1]), float(p[3]), float(p[5])))
            except ValueError: pass
vin, vout, vg = rows[-1]
vfm = abs(vin - vout)
iload = vout / rload
if scheme == "diode":
    ploss = vfm * abs(iload)
    vgs = float("nan")
else:
    vsrc = vout
    vgs = vg - vsrc
    ploss = (vin - vout) * iload
eta = vout / vin * 100.0 if vin != 0 else float("nan")
print(f"SIM tag={tag} scheme={scheme} Vbat={vbat:+.1f} Rload={rload:.0f}ohm gate={gate} "
      f"Vin={vin:.6f} Vout={vout:.6f} Vdrop={vfm:.6f} Iload={iload:.6f} "
      f"Vgs={vgs:.4f} Ploss_mW={ploss*1000:.3f} eff_pct={eta:.2f}")
EOP
}

# tag scheme vbat rload gate
run_case diode_fwd_1a    diode +12 12 out >> "$OUT"
run_case diode_fwd_2a    diode +12 6  out >> "$OUT"
run_case diode_rev_1a    diode -12 12 out >> "$OUT"
run_case pmos_fwd_1a     pmos  +12 12 g  >> "$OUT"
run_case pmos_fwd_2a     pmos  +12 6  g  >> "$OUT"
run_case pmos_rev_1a     pmos  -12 12 g  >> "$OUT"
run_case pmos_gate_to_in   pmos  +12 12 in >> "$OUT"
echo "RUN_DONE" >> "$OUT"
