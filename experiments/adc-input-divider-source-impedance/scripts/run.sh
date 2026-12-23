#!/usr/bin/env bash
# CB012: ADC 分压输入源阻抗与采样电容加载实测（ngspice-47）
set -euo pipefail

ROOT="$(cd "$(dirname "$0")/.." && pwd)"
OUT="$ROOT/results/run1.log"
TMP="$(mktemp -d /tmp/cb012-adc.XXXXXX)"
trap 'rm -rf "$TMP"' EXIT

VDD=3.3
CS=10p
RON=100
T_CLOSE=10u
T_END=40u
STEP=0.2n

{
  echo "COMMAND: bash scripts/run.sh"
  echo "===== ENVIRONMENT ====="
  echo "UTC $(date -u '+%Y-%m-%dT%H:%M:%SZ')"
  ngspice -v | head -2
  echo "VDD=3.3V CS=10pF RON=100ohm T_CLOSE=10u T_END=40u ADC=12bit (1 LSB=0.805664mV, 1/2 LSB=0.402832mV)"
  echo "Ileak>0 means current sinking from ADC pin to ground (worst-case divider pull-down)"
  echo "===== MATRIX (2 dividers x 2 sample windows x 2 leakage levels) ====="
} > "$OUT"

run_case() {
  local rtop="$1" rbot="$2" ts="$3" ileak="$4" tag="$5"
  local sp="$TMP/${tag}.sp" dat="$TMP/${tag}.dat"
  cat > "$sp" <<EON
ADC divider source impedance + sample capacitor
Vdd vdd 0 DC ${VDD}
Rtop vdd vin ${rtop}
Rbot vin 0 ${rbot}
Ileak vin 0 DC ${ileak}u
Rinit cs 0 1T
C1 cs 0 ${CS}
S1 vin cs ctrl 0 SMOD
.model SMOD SW(Ron=${RON} Roff=1e12 Vt=0.5 Vh=0.1)
Vctrl ctrl 0 PULSE(0 1 ${T_CLOSE} 1n 1n ${ts}u 60u)
.ic V(cs)=0
.tran ${STEP} ${T_END} uic
.control
run
wrdata ${dat} V(vin) V(cs)
.endc
.end
EON
  ngspice -b "$sp" > "$TMP/${tag}.log" 2>&1
  python3 - "$dat" "$rtop" "$rbot" "$ts" "$ileak" "$tag" >> "$OUT" <<'EOP'
import sys

dat, rtop, rbot, ts, ileak, tag = sys.argv[1:]
rtop_v = float(rtop.rstrip("k")) * 1e3
rbot_v = float(rbot.rstrip("k")) * 1e3
vdd = 3.3
videal = vdd * rbot_v / (rtop_v + rbot_v)
rth = rtop_v * rbot_v / (rtop_v + rbot_v)
tau_ns = (rth + 100.0) * 10e-12 * 1e9
t_pre = 9e-6
t_close = 10e-6
t_sample = t_close + float(ts) * 1e-6 + 0.3e-6
t_end = 40e-6

rows = []
with open(dat) as f:
    for line in f:
        p = line.split()
        if len(p) >= 4:
            try:
                rows.append((float(p[0]), float(p[1]), float(p[3])))
            except ValueError:
                pass

def nearest(target):
    return min(rows, key=lambda r: abs(r[0] - target))

pre = nearest(t_pre)
samp = nearest(t_sample)
fin = nearest(t_end)
dc_err_mv = (pre[1] - videal) * 1000.0
acq_err_mv = (pre[1] - samp[2]) * 1000.0
tot_err_mv = (videal - samp[2]) * 1000.0
hold_droop_mv = (samp[2] - fin[2]) * 1000.0
lsb_mv = vdd * 1000.0 / 4096.0
print(f"SIM tag={tag} rtop={rtop} rbot={rbot} ts_us={ts} ileak_ua={ileak} "
      f"Rth_ohm={rth:.1f} tau_ns={tau_ns:.2f} "
      f"Videal={videal:.6f} Vdiv_pre={pre[1]:.6f} "
      f"Vcs_ts={samp[2]:.6f} Vcs_hold={fin[2]:.6f} "
      f"dc_err_mV={dc_err_mv:.3f} dc_err_lsb12={dc_err_mv/lsb_mv:.2f} "
      f"acq_err_mV={acq_err_mv:.3f} acq_err_lsb12={acq_err_mv/lsb_mv:.2f} "
      f"total_err_mV={tot_err_mv:.3f} total_err_lsb12={tot_err_mv/lsb_mv:.2f} "
      f"hold_droop_mV={hold_droop_mv:.4f}")
EOP
}

for rpair in "10k 10k" "100k 100k"; do
  set -- $rpair
  for ts in 1 4; do
    for ileak in 0 1; do
      tag="$(echo "${1}_${ts}us_i${ileak}" | tr -d 'k')"
      run_case "$1" "$2" "$ts" "$ileak" "$tag"
    done
  done
done

{
  echo "===== ANALYSIS: 12-bit 1/2 LSB settling requirement ====="
  python3 - <<'EOP'
import math
vdd, lsb = 3.3, 3.3/4096
for rth, step in [(5e3, 1.65), (50e3, 1.60)]:
    tau = (rth + 100) * 10e-12
    ts_min = tau * math.log(step / (lsb/2))
    print(f"MIN_TS rth_ohm={rth:.0f} tau_ns={tau*1e9:.2f} "
          f"step_V={step:.3f} half_lsb_mV={lsb*500:.4f} "
          f"ts_min_half_lsb_us={ts_min*1e6:.3f}")
EOP
  echo "RUN_DONE"
} >> "$OUT"
