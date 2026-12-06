#!/bin/bash
# LDO ground current vs load — steady-state operating points for two pass-device
# architectures. Teaching behavioral model, ngspice-47. For every load point a
# netlist is generated from the template and run with ngspice -b; the last
# transient sample (loop settled, input rail constant after 2us) is the
# operating point used by extract.py.
set -euo pipefail
cd "$(dirname "$0")"

TPL=ldo_ignd_template.cir
NGSPICE="${NGSPICE:-ngspice}"

# 10 points from 10uA light load to 300mA heavy load
POINTS=(10u 30u 100u 300u 1m 3m 10m 30m 100m 300m)

# CMOS PMOS pass: driver standing current plus capped adaptive term
CMOS_DRV='Bdrv_cur ndrv 0 I={3u + min(0.0006*__ILOAD__,120u)}'
# Bipolar NPN pass: real load-proportional base drive, beta = 80
BJT_DRV='Bdrv_cur ndrv 0 I={3u + __ILOAD__/80}'

run_one () {
  local arch="$1" iload="$2" drv="$3"
  local tag="${arch}_${iload}"
  sed -e "s#__DRV__#${drv}#g" \
      -e "s/__ILOAD__/${iload}/g" \
      -e "s/__TAG__/${tag}/g" "$TPL" > "${tag}.cir"
  (
    echo "\$ $NGSPICE -b ${tag}.cir"
    if "$NGSPICE" -b "${tag}.cir"; then rc=0; else rc=$?; fi
    echo "\$ echo rc=${rc}"
    exit "$rc"
  ) > "run-${tag}.log" 2>&1
  echo "done ${tag}"
}

for p in "${POINTS[@]}"; do
  run_one cmos "$p" "$CMOS_DRV"
  run_one bjt  "$p" "$BJT_DRV"
done
