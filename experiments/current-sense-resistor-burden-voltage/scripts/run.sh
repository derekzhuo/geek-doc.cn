#!/usr/bin/env bash
# CB026: 采样电阻压降(burden voltage)、功耗与 ADC 量程取舍（ngspice-47）
set -euo pipefail

ROOT="$(cd "$(dirname "$0")/.." && pwd)"
OUT="$ROOT/results/run1.log"
TMP="$(mktemp -d /tmp/cb026-shunt.XXXXXX)"
trap 'rm -rf "$TMP"' EXIT

{
  echo "COMMAND: bash scripts/run.sh"
  echo "===== ENVIRONMENT ====="
  echo "UTC $(date -u '+%Y-%m-%dT%H:%M:%SZ')"
  ngspice -v | head -2
  echo "VRAIL=12V GAIN=50 ADC=12bit@3.3V (1LSB=0.805664mV)"
  echo "Low-side shunt: Iload forces current through Rsense to ground; Vcm = burden voltage"
  echo "Amplifier macro: Eamp TABLE slope 50 (0->0V, 66mV->3.3V), clamps at 3.3V"
  echo "===== MATRIX (3 shunts x 2 load currents) ====="
} > "$OUT"

run_case() {
  local tag="$1" r_mohm="$2" i_amp="$3"
  local sp="$TMP/${tag}.sp" dat="$TMP/${tag}.dat"
  local r_ohm
  r_ohm=$(python3 -c "print($r_mohm/1000)")
  cat > "$sp" <<EON
* CB026 shunt resistor burden scenario: ${tag}
Iload vin sense_hi DC ${i_amp}
Rsense sense_hi 0 ${r_ohm}
Eamp amp_out 0 sense_hi 0 TABLE (0,0) (0.066,3.3) (0.2,3.3)
Ramp amp_out 0 1G
.op
.control
run
wrdata ${dat} V(sense_hi) V(amp_out)
.endc
.end
EON
  ngspice -b "$sp" > "$TMP/${tag}.log" 2>&1
  python3 - "$dat" "$tag" "$r_mohm" "$i_amp" >> "$OUT" <<'EOP'
import sys
dat, tag, r_mohm, i_amp = sys.argv[1:]
r_mohm, i_amp = float(r_mohm), float(i_amp)
last = None
with open(dat) as f:
    for line in f:
        p = line.split()
        if len(p) >= 4:
            try: last = (float(p[1]), float(p[3]))
            except ValueError: pass
vburden, vamp = last
r_ohm = r_mohm / 1000.0
vdd = 12.0
p_mw = i_amp * i_amp * r_ohm * 1000.0
v_ideal = 50.0 * i_amp * r_ohm
lsb_ma = 3.3 / (4096.0 * 50.0 * r_ohm) * 1000.0
vfs_node = 3.3 / 50.0
sat = "SATURATED" if v_ideal > 3.3 else "IN_RANGE"
print(f"SIM tag={tag} R_mohm={r_mohm:.1f} I_A={i_amp:.1f} "
      f"burden_mV={vburden*1000:.3f} burden_pct={vburden/vdd*100:.3f} "
      f"P_mW={p_mw:.3f} Vcm_V={vburden:.5f} "
      f"amp_ideal_V={v_ideal:.4f} amp_sim_V={vamp:.4f} "
      f"current_LSB_mA={lsb_ma:.3f} {sat}")
EOP
}

for r in 10 50 100; do
  for i in 1 5; do
    run_case "r${r}mohm_i${i}a" "$r" "$i" >> "$OUT"
  done
done

{
  echo "===== DESIGN WINDOW (GAIN=50, ADC=3.3V, 12bit) ====="
  python3 - <<'EOP'
for i in (1.0, 5.0):
    r_max = 3.3 / (50.0 * i) * 1000
    r_min_10ma = (3.3/4096.0) / (50.0 * 0.010) * 1000
    r_min_1ma = (3.3/4096.0) / (50.0 * 0.001) * 1000
    print(f"WINDOW I_A={i:.1f} R_max_mohm={r_max:.3f} "
          f"R_min_for_10mA_LSB_mohm={r_min_10ma:.3f} "
          f"R_min_for_1mA_LSB_mohm={r_min_1ma:.3f}")
EOP
  echo "RUN_DONE"
} >> "$OUT"
