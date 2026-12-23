#!/usr/bin/env bash
# CB028: potentiometer divider loading, ngspice-47 DC operating point sweep
# Vin=3.3V, Rpot=10kohm, wiper k=Rlower/Rpot, Rload from wiper to ground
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
  echo "Vin=3.3V Rpot=10kohm k in {0.10,0.25,0.50,0.75,0.90} Rload in {1k,10k,100k,open}"
  echo "====="
} > "$OUT"

python3 - "$TMP" "$OUT" <<'PY'
import os, subprocess, sys
tmp, out = sys.argv[1], sys.argv[2]
Vin = 3.3
Rpot = 10000.0
ks = [0.10, 0.25, 0.50, 0.75, 0.90]
loads = [("1k", 1000.0), ("10k", 10000.0), ("100k", 100000.0), ("open", None)]

def ohm(v):
    if v >= 1e9: return "1G"
    for s, d in (("Meg", 1e6), ("k", 1e3)):
        if v >= d and abs(v/d - round(v/d)) < 1e-9:
            return "%g%s" % (round(v/d), s)
    return "%g" % v

max_diff = 0.0
with open(out, "a") as f:
    f.write("===== MATRIX (5 wiper positions x 4 loads) =====\n")
for k in ks:
    rup = (1.0 - k) * Rpot
    rlo = k * Rpot
    for lname, rload in loads:
        tag = "k%02d_%s" % (round(k * 100), lname)
        net = os.path.join(tmp, tag + ".sp")
        with open(net, "w") as f:
            f.write("* CB028 potentiometer divider loading case %s\n" % tag)
            f.write("Vin in 0 DC 3.3\n")
            f.write("Rup in w %s\n" % ohm(rup))
            f.write("Rlo w 0 %s\n" % ohm(rlo))
            if rload is not None:
                f.write("Rload w 0 %s\n" % ohm(rload))
            f.write(".op\n.control\nrun\nwrdata %s V(in) V(w)\n.endc\n.end\n" % os.path.join(tmp, tag + ".dat"))
        res = subprocess.run(["ngspice", "-b", net], capture_output=True, text=True, check=True)
        dat = os.path.join(tmp, tag + ".dat")
        vout = None
        with open(dat) as f:
            for line in f:
                p = line.split()
                if len(p) >= 4:
                    try: vout = float(p[3])
                    except ValueError: pass
        if vout is None:
            raise RuntimeError("cannot parse V(w) for %s: %s" % (tag, res.stdout[-500:]))
        ideal = k * Vin
        err = ideal - vout
        err_pct = 100.0 * err / ideal
        iload = 0.0 if rload is None else vout / rload
        ipot = (3.3 - vout) / rup
        ppot = (3.3 - vout) * ipot + vout * (vout / rlo)
        pload = vout * iload
        # independent analytic check: Rlo || Rload against Rup
        rdown = rlo if rload is None else (rlo * rload) / (rlo + rload)
        vana = Vin * rdown / (rup + rdown)
        max_diff = max(max_diff, abs(vout - vana))
        with open(out, "a") as f:
            f.write("SIM tag=%s k=%.2f Rpot=10kohm Rload=%s Vin=%.6f Vout=%.6f Videal=%.6f err_V=%.6f err_pct=%.3f Iload_mA=%.4f Ppot_mW=%.4f Pload_mW=%.4f\n" %
                    (tag, k, lname, Vin, vout, ideal, err, err_pct, iload * 1e3, ppot * 1e3, pload * 1e3))
with open(out, "a") as f:
    f.write("CHECK max_abs(Vsim-Vanalytic)=%.9f V\n" % max_diff)
PY
echo "RUN_DONE" >> "$OUT"
