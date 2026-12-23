#!/usr/bin/env bash
# CB013: 运放虚短失效边界（ngspice-47 行为级单电源模型，6 场景）
set -euo pipefail

ROOT="$(cd "$(dirname "$0")/.." && pwd)"
OUT="$ROOT/results/run1.log"
TMP="$(mktemp -d /tmp/cb013-opamp.XXXXXX)"
trap 'rm -rf "$TMP"' EXIT

{
  echo "COMMAND: bash scripts/run.sh"
  echo "===== ENVIRONMENT ====="
  echo "UTC $(date -u '+%Y-%m-%dT%H:%M:%SZ')"
  ngspice -v | head -2
  echo "MODEL: single-supply 3.3V behavioral opamp (teaching macro, not a vendor model)"
  echo "  Eder: der = V(inp) - V(inn)"
  echo "  Ecm: cmoff = 1e-6*Vin for Vin<=2.8V, ramps to 0.5V at Vin=3.2V (input-pair CM excursion)"
  echo "  Esum: ders = der - cmoff"
  echo "  E1 TABLE: A_OL=46774 slope between -31uV->0.2V and +31uV->3.1V, rails 0.2V / 3.1V"
  echo "  Rout eout out 150ohm (finite output drive)"
  echo "  virtual short criterion: |V+ - V-| < 1/2 LSB (12bit@3.3V = 0.402832mV)"
  echo "===== SCENARIOS ====="
} > "$OUT"

run_case() {
  local tag="$1" vinp="$2" rfb="$3" rg="$4" rload="$5"
  local sp="$TMP/${tag}.sp" dat="$TMP/${tag}.op"
  local fb_lines
  if [[ "$rfb" == "OPEN" ]]; then
    fb_lines="Vref inn 0 DC 1.65"
  else
    fb_lines="Rfb out inn ${rfb}
Rg inn 0 ${rg}"
  fi
  cat > "$sp" <<EON
* CB013 opamp virtual-short scenario: ${tag}
Vinp inp 0 DC ${vinp}
Eder der 0 inp inn 1
Ecm cmoff 0 inp 0 TABLE (0,0) (2.8,2.8e-6) (3.2,0.5000028)
Esum ders 0 der cmoff 1
E1 eout 0 ders 0 TABLE (-0.1,0.2) (-0.000031,0.2) (0.000031,3.1) (0.1,3.1)
Rout eout out 150
Rload out 0 ${rload}
${fb_lines}
.op
.control
run
wrdata ${dat} V(inp) V(inn) V(eout) V(out) V(ders)
.endc
.end
EON
  ngspice -b "$sp" > "$TMP/${tag}.log" 2>&1
  python3 - "$dat" "$tag" "$rfb" "$rg" <<'EOP'
import sys
dat, tag, rfb, rg = sys.argv[1:]
# wrdata pairs: t, V(inp), t, V(inn), t, V(eout), t, V(out), t, V(ders)
last = None
with open(dat) as f:
    for line in f:
        p = line.split()
        if len(p) >= 10:
            try:
                last = tuple(float(x) for x in (p[1], p[3], p[5], p[7], p[9]))
            except ValueError:
                pass
vp, vn, eout, vout, ders = last
diff_mv = (vp - vn) * 1000.0
def ohm(s):
    if s == "OPEN":
        return float("inf")
    mul = 1e9 if s.endswith("G") else (1e3 if s.endswith("k") else 1.0)
    return float(s.rstrip("kG")) * mul
rfb_v, rg_v = ohm(rfb), ohm(rg)
noise_gain = 1.0 + rfb_v / rg_v if rfb_v < 1e8 and rg_v < 1e8 else float("nan")
iout_ma = (eout - vout) / 150.0 * 1000.0
status = "VIRTUAL_SHORT_OK" if abs(diff_mv) < 0.402832 else "VIRTUAL_SHORT_BROKEN"
print(f"CASE tag={tag} vinp={vp:.6f} vinn={vn:.6f} eout={eout:.6f} vout={vout:.6f} "
      f"diff_mV={diff_mv:.4f} diff_lsb12={diff_mv/0.805664:.2f} "
      f"noise_gain={noise_gain:.2f} iout_mA={iout_ma:.3f} {status}")
EOP
}

# tag vinp rfb rg rload
run_case follower_linear  1.65  1     1G    10k    >> "$OUT"
run_case gain10_linear    0.20  9k    1k    10k    >> "$OUT"
run_case gain10_sat       0.50  9k    1k    10k    >> "$OUT"
run_case open_loop        1.62  OPEN  OPEN  10k    >> "$OUT"
run_case overload         1.65  1     1G    50     >> "$OUT"
run_case cm_out_of_range  3.20  1     1G    10k    >> "$OUT"
echo "RUN_DONE" >> "$OUT"
