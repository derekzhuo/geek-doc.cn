#!/bin/bash
# LDO startup inrush vs current-limit interaction — full experiment matrix
# Teaching behavioral model, ngspice-47. Regenerates every .cir from the template,
# runs ngspice -b, keeps one raw log per run and one CSV per run.
set -euo pipefail
cd "$(dirname "$0")"

TPL=ldo_startup_template.cir
NGSPICE="${NGSPICE:-ngspice}"

FOLD='Blim ng 0 I={-0.5*max(0,i(Vsense)-(0.1+0.7*min(v(vout)/2.0,1)))}'
FIXED='Blim ng 0 I={-0.5*max(0,i(Vsense)-0.8)}'
# 300mA constant-current load with 0.2V compliance ramp, so it cannot pull Vout negative
CCLOAD='Bload vout 0 I={0.3*max(0,min(1,v(vout)/0.2))}'

run_one () {
  local tag="$1" cout="$2" load="$3" tss="$4" limit="$5"
  sed -e "s/__COUT__/${cout}/g" \
      -e "s#__LOAD__#${load}#g" \
      -e "s/__TSS__/${tss}/g" \
      -e "s#__LIMIT__#${limit}#g" \
      -e "s/__TAG__/${tag}/g" "$TPL" > "${tag}.cir"
  "$NGSPICE" -b "${tag}.cir" > "run-${tag}.log" 2>&1
  echo "done ${tag}"
}

# Resistive-load matrix: 3 Cout x 2 loads x 2 soft-start times, foldback limit
for cout in 1u 10u 47u; do
  for rl in 33 10; do
    for tss in 50u 500u; do
      tag="m_c${cout}_r${rl}_s${tss}"
      run_one "$tag" "$cout" "Rload vout 0 ${rl}" "$tss" "$FOLD"
    done
  done
done

# Near-abrupt 5us soft-start: exposes overshoot when Cout is too small to absorb
# the current-limit-bounded charge pulse
for cout in 1u 10u 47u; do
  run_one "os_c${cout}" "$cout" "Rload vout 0 33" 5u "$FOLD"
done

# Failure region and recovery: 300mA constant-current load
run_one "lock_fold_s200u"  10u "$CCLOAD" 200u  "$FOLD"
run_one "lock_fixed_s200u" 10u "$CCLOAD" 200u  "$FIXED"
run_one "lock_fold_s1m"    10u "$CCLOAD" 1m    "$FOLD"
