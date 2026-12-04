#!/usr/bin/env bash
# LC015 证据采集：同一 RTL/TB 的无波形、VCD、FST 三形态
# 运行耗时（5 轮）、峰值 RSS、波形体积、签名一致性、波形互转与关键沿校验。
set -euo pipefail
cd "$(dirname "$0")"

CYCLES=200000
ROUNDS=5
R=results
mkdir -p "$R"

echo '== environment =='
{
  date -u +'date_utc=%Y-%m-%dT%H:%M:%SZ'
  uname -a
  echo "nproc=$(nproc)"
  verilator --version
  g++ --version | head -1
  echo "fst2vcd: $(fst2vcd --help 2>&1 | head -2 | tail -1 | awk '{print $1, $2}')"
  echo "vcd2fst: $(vcd2fst --help 2>&1 | head -2 | tail -1 | awk '{print $1, $2}')"
} > "$R/env.log"

echo '== clean build all three variants =='
make clean >/dev/null
mkdir -p waves
{
  echo '$ make all'
  /usr/bin/time -v -o "$R/build.time" make all
  cat "$R/build.time" | grep -E 'wall clock|Maximum resident'
} > "$R/build.log" 2>&1

echo '== runtime: 5 rounds each, wall time and peak RSS =='
for t in notrace vcd fst; do
  : > "$R/run-$t.log"
  for i in $(seq 1 "$ROUNDS"); do
    rm -f waves/tb.vcd waves/tb.fst
    if [ "$t" = notrace ]; then
      cmd="./sim-notrace --cycles $CYCLES"
      /usr/bin/time -v -o /tmp/lc015.time ./sim-notrace --cycles "$CYCLES" > /tmp/lc015.out
    else
      cmd="./sim-$t --cycles $CYCLES --trace waves/tb.$t"
      /usr/bin/time -v -o /tmp/lc015.time ./sim-"$t" --cycles "$CYCLES" \
        --trace "waves/tb.$t" > /tmp/lc015.out
    fi
    {
      echo "--- round $i ---"
      echo "\$ $cmd"
      cat /tmp/lc015.out
      grep -E 'wall clock|Maximum resident' /tmp/lc015.time
    } >> "$R/run-$t.log"
  done
done

echo '== final waveforms and byte sizes =='
./sim-vcd --cycles "$CYCLES" --trace waves/tb.vcd > "$R/final-vcd.log"
./sim-fst --cycles "$CYCLES" --trace waves/tb.fst > "$R/final-fst.log"
./sim-notrace --cycles "$CYCLES" > "$R/final-notrace.log"
{
  echo '$ ls -l waves/'
  ls -l waves/
  echo '$ du -h waves/*'
  du -h waves/tb.vcd waves/tb.fst
  echo '$ ratio vcd/fst'
  python3 - <<'PY'
import os
v = os.path.getsize('waves/tb.vcd')
f = os.path.getsize('waves/tb.fst')
print(f'vcd={v} fst={f} ratio={v/f:.1f}x')
PY
} > "$R/size.log"

{
  echo '$ stat -c "%n %s bytes" waves/tb.vcd waves/tb.fst'
  stat -c '%n %s bytes' waves/tb.vcd waves/tb.fst
} >> "$R/size.log"

echo '== signature equivalence =='
{
  cat "$R/final-notrace.log" | grep signature
  cat "$R/final-vcd.log"      | grep signature
  cat "$R/final-fst.log"      | grep signature
} > "$R/signature.log"

echo '== waveform round-trip and key-edge verification =='
# FST -> VCD 回转，与原生 VCD 比较同一信号的跳变次数；容器内无权 drop_caches，
# 冷读以「新进程首次全量转换」近似，连续三轮记录页缓存效应（限制见正文）。
{
  echo '$ fst2vcd waves/tb.fst -o waves/roundtrip.vcd (round 1-3)'
  for i in 1 2 3; do
    /usr/bin/time -f "round$i wall=%e maxrss=%MKB" fst2vcd waves/tb.fst -o waves/roundtrip.vcd
  done
  echo '$ vcd2fst waves/tb.vcd waves/ref.fst (round 1-3)'
  for i in 1 2 3; do
    /usr/bin/time -f "round$i wall=%e maxrss=%MKB" vcd2fst waves/tb.vcd waves/ref.fst
  done
  echo '--- global signal/time markers ---'
  echo -n 'native VCD  $var count : '; grep -c '\$var ' waves/tb.vcd || true
  echo -n 'FST->VCD    $var count : '; grep -c '\$var ' waves/roundtrip.vcd || true
  echo -n 'native VCD  time steps  : '; grep -c '^#' waves/tb.vcd || true
  echo -n 'FST->VCD    time steps  : '; grep -c '^#' waves/roundtrip.vcd || true
  echo '--- channel[0] lfsr transition counts (scope-local short id) ---'
  for f in waves/tb.vcd waves/roundtrip.vcd; do
    id=$(awk '/g_channels\[0\]/{f=1} f && /lfsr/{print $4; exit}' "$f")
    echo "$f lfsr id=$id transitions=$(grep -c " ${id}\$" "$f" || true)"
  done
  echo '--- header sanity ---'
  head -8 waves/tb.vcd
  echo '...'
  head -8 waves/roundtrip.vcd
} > "$R/roundtrip.log" 2>&1

echo '== done; results in results/ =='
ls -1 "$R"
