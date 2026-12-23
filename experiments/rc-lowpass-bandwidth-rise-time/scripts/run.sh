#!/usr/bin/env bash
# CB014: RC 低通截止频率、10%-90% 上升时间与负载效应实测（ngspice-47）
set -euo pipefail

ROOT="$(cd "$(dirname "$0")/.." && pwd)"
OUT="$ROOT/results/run1.log"
TMP="$(mktemp -d /tmp/cb014-rc.XXXXXX)"
trap 'rm -rf "$TMP"' EXIT

{
  echo "COMMAND: bash scripts/run.sh"
  echo "===== ENVIRONMENT ====="
  echo "UTC $(date -u '+%Y-%m-%dT%H:%M:%SZ')"
  ngspice -v | head -2
  echo "Vstep=0->1V (tr=1ns), AC 1Hz..10MHz dec20, fc at -3dB relative to DC gain"
  echo "tr definition: 10% -> 90% of final Vout; theory tr = ln(9)*tau = 2.19722*tau ~ 0.35/fc"
  echo "===== MATRIX (R, C, optional Rload) ====="
} > "$OUT"

run_case() {
  local tag="$1" r="$2" c="$3" rload="$4"
  local sp="$TMP/${tag}.sp" acd="$TMP/${tag}.ac" trd="$TMP/${tag}.tr"
  local r_ohm c_f rl_ohm tend tau_s
  r_ohm=$(echo "$r" | sed 's/k/000/;s/M/000000/')
  c_f=$(echo "$c" | sed 's/n/e-9/;s/p/e-12/;s/u/e-6/')
  if [[ "$rload" == "none" ]]; then
    rl_ohm=0
    tau_s=$(python3 -c "print($r_ohm*$c_f)")
  else
    rl_ohm=$(echo "$rload" | sed 's/k/000/;s/M/000000/')
    tau_s=$(python3 -c "print(($r_ohm*$rl_ohm/($r_ohm+$rl_ohm))*$c_f)")
  fi
  read -r tend tstep tend2 <<< "$(python3 -c "t=20*$tau_s; print(f'{t:.9e} {t/4000:.9e} {2*t:.9e}')")"

  local load_line=""
  if [[ "$rload" != "none" ]]; then
    load_line="Rload out 0 ${rload}"
  fi
  cat > "$sp" <<EON
* CB014 RC lowpass scenario: ${tag}
Vin in 0 DC 0 AC 1 PULSE(0 1 0 1n 1n ${tend} ${tend2})
R1 in out ${r}
C1 out 0 ${c}
${load_line}
.control
ac dec 20 1 10Meg
wrdata ${acd} vdb(out)
tran ${tstep} ${tend} uic
wrdata ${trd} V(out)
.endc
.end
EON
  ngspice -b "$sp" > "$TMP/${tag}.log" 2>&1
  python3 - "$acd" "$trd" "$tag" "$r" "$c" "$rload" "$r_ohm" "$c_f" "$rl_ohm" "$tau_s" >> "$OUT" <<'EOP'
import sys, math
acd, trd, tag, r, c, rload, r_ohm, c_f, rl_ohm, tau_s = sys.argv[1:]
r_ohm, c_f, tau_s = float(r_ohm), float(c_f), float(tau_s)
rl_ohm = 0.0 if rl_ohm == "0" else float(rl_ohm)

ac = []
with open(acd) as f:
    for line in f:
        p = line.split()
        if len(p) >= 2:
            try: ac.append((float(p[0]), float(p[1])))
            except ValueError: pass
dc_db = ac[0][1]
target = dc_db - 3.0
fc = None
for (f1, d1), (f2, d2) in zip(ac, ac[1:]):
    if d1 >= target >= d2:
        frac = (d1 - target) / (d1 - d2)
        fc = math.exp(math.log(f1) + frac * (math.log(f2) - math.log(f1)))
        break

tr = []
with open(trd) as f:
    for line in f:
        p = line.split()
        if len(p) >= 2:
            try: tr.append((float(p[0]), float(p[1])))
            except ValueError: pass
vfin = tr[-1][1]
def cross(frac):
    v = frac * vfin
    for (t1, v1), (t2, v2) in zip(tr, tr[1:]):
        if v1 <= v <= v2:
            return t1 + (v - v1) / (v2 - v1) * (t2 - t1)
    return None
t10, t90 = cross(0.1), cross(0.9)
tr_ns = (t90 - t10) * 1e9
tau_th = tau_s if rl_ohm == 0 else (r_ohm * rl_ohm / (r_ohm + rl_ohm)) * c_f
fc_th = 1.0 / (2 * math.pi * tau_th)
dc_gain_th = 1.0 if rl_ohm == 0 else rl_ohm / (r_ohm + rl_ohm)
print(f"SIM tag={tag} R={r} C={c} Rload={rload} "
      f"tau_th_us={tau_th*1e6:.4f} dc_gain_th={dc_gain_th:.5f} dc_gain_sim={10**(dc_db/20):.5f} "
      f"fc_th_kHz={fc_th/1e3:.4f} fc_sim_kHz={fc/1e3:.4f} "
      f"tr_th_us={2.1972246*tau_th*1e6:.4f} tr_sim_us={tr_ns/1e3:.4f} "
      f"rule035_us={0.35/fc*1e6:.4f}")
EOP
}

# tag R C Rload
run_case r1k_c1n   1k   1n   none   >> "$OUT"
run_case r10k_c1n  10k  1n   none   >> "$OUT"
run_case r1k_c10n  1k   10n  none   >> "$OUT"
run_case r10k_c10n_rl10k 10k 10n 10k >> "$OUT"
run_case r10k_c1n_rl1k   10k 1n  1k  >> "$OUT"
echo "RUN_DONE" >> "$OUT"
