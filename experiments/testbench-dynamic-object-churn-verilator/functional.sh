#!/usr/bin/env bash
# 功能等价验证：三种 driver 策略处理同一事务流，事务级与管脚级双校验和必须逐字一致；
# 另覆盖尾包（事务数不能被槽位数整除）、不同池容量与注错阴性对照。
set -euo pipefail

cd "$(dirname "$0")"
SIM=./obj/sim/tb_churn
LOG=results/functional.log
: > "$LOG"

run() {
    echo "\$ $SIM $*" | tee -a "$LOG"
    "$SIM" "$@" 2>&1 | tee -a "$LOG"
}

extract() {
    # $1 日志片段文件，$2 字段名
    grep '^RESULT' "$1" | sed -n "s/.* $2=\([^ ]*\).*/\1/p"
}

TMP=$(mktemp -d)
trap 'rm -rf "$TMP"' EXIT

# 100003 是质数，确保对 16 槽与 7 槽都产生非整除尾包
for m in NEW POOL RING; do
    run +MODE="$m" +TXNS=100003 +POOL=16 > "$TMP/$m.log"
done
run +MODE=RING +TXNS=100003 +POOL=7   > "$TMP/RING7.log"

sb_new=$(extract "$TMP/NEW.log"   sb_checksum)
sb_pol=$(extract "$TMP/POOL.log"  sb_checksum)
sb_rng=$(extract "$TMP/RING.log"  sb_checksum)
sb_r7=$(extract  "$TMP/RING7.log" sb_checksum)
pn_new=$(extract "$TMP/NEW.log"   pin_checksum)
pn_pol=$(extract "$TMP/POOL.log"  pin_checksum)
pn_rng=$(extract "$TMP/RING.log"  pin_checksum)
pn_r7=$(extract  "$TMP/RING7.log" pin_checksum)

echo "---- checksum matrix ----" | tee -a "$LOG"
for f in NEW POOL RING RING7; do
    grep '^RESULT' "$TMP/$f.log" | tee -a "$LOG"
done

fail=0
[ "$sb_new" = "$sb_pol" ] && [ "$sb_new" = "$sb_rng" ] && [ "$sb_new" = "$sb_r7" ] || { echo "FAIL: sb_checksum divergence" | tee -a "$LOG"; fail=1; }
[ "$pn_new" = "$pn_pol" ] && [ "$pn_new" = "$pn_rng" ] && [ "$pn_new" = "$pn_r7" ] || { echo "FAIL: pin_checksum divergence" | tee -a "$LOG"; fail=1; }

# 注错阴性对照：同一 id 翻转同一比特，三种模式必须报出同一个新校验和，且与基线不同
for m in NEW POOL RING; do
    run +MODE="$m" +TXNS=100003 +POOL=16 +INJECT=12345 > "$TMP/${m}-inj.log"
done
inj_new=$(extract "$TMP/NEW-inj.log"  sb_checksum)
inj_pol=$(extract "$TMP/POOL-inj.log" sb_checksum)
inj_rng=$(extract "$TMP/RING-inj.log" sb_checksum)
[ "$inj_new" = "$inj_pol" ] && [ "$inj_new" = "$inj_rng" ] || { echo "FAIL: injected checksum divergence" | tee -a "$LOG"; fail=1; }
[ "$inj_new" != "$sb_new" ] || { echo "FAIL: injection not detected by checksum" | tee -a "$LOG"; fail=1; }
echo "inject checksum baseline=$sb_new injected=$inj_new" | tee -a "$LOG"

# 构造计数账：三种 driver 在 initial 阶段都会被构造，池/环各预分配 pool_k 个对象，
# 构成 2*pool_k 的固定背景；NEW 在此背景之上每包再构造一次
ctor_new=$(extract "$TMP/NEW.log" ctor)
ctor_pol=$(extract "$TMP/POOL.log" ctor)
ctor_rng=$(extract "$TMP/RING.log" ctor)
echo "ctor counts NEW=$ctor_new POOL=$ctor_pol RING=$ctor_rng (background=$((2 * 16)))" | tee -a "$LOG"
[ "$ctor_new" = "$((100003 + 32))" ] || { echo "FAIL: NEW ctor count" | tee -a "$LOG"; fail=1; }
[ "$ctor_pol" = "32" ] || { echo "FAIL: POOL ctor count" | tee -a "$LOG"; fail=1; }
[ "$ctor_rng" = "32" ] || { echo "FAIL: RING ctor count" | tee -a "$LOG"; fail=1; }
grep -q 'mismatch\|%Error' "$LOG" && { echo "FAIL: runtime error in log" | tee -a "$LOG"; fail=1; } || true

if [ "$fail" -eq 0 ]; then
    echo "FUNCTIONAL ALL-OK" | tee -a "$LOG"
    exit 0
fi
exit 1
