#!/usr/bin/env bash
# 证据采集：5 个线程构建（1/2/4/8/12）的构建成本、五轮运行墙钟/CPU 时间/
# 峰值内存、跨线程数与重复运行的签名确定性。
set -euo pipefail
cd "$(dirname "$0")"

CYCLES=1000000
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
  grep -m1 'model name' /proc/cpuinfo
} > "$R/env.log"

echo '== clean build each thread variant =='
for n in 1 2 4 8 12; do
  rm -rf obj/t$n sim-t$n
  {
    echo "\$ make sim-t$n"
    /usr/bin/time -v -o "$R/build-t$n.time" make sim-t$n
    grep -E 'wall clock|Maximum resident' "$R/build-t$n.time"
  } > "$R/build-t$n.log" 2>&1
done

echo '== runtime: 5 rounds each variant =='
for n in 1 2 4 8 12; do
  : > "$R/run-t$n.log"
  cmd="./sim-t$n --cycles $CYCLES"
  for i in $(seq 1 "$ROUNDS"); do
    /usr/bin/time -v -o /tmp/lc014.time ./sim-t$n --cycles "$CYCLES" > /tmp/lc014.out
    {
      echo "--- round $i ---"
      echo "\$ $cmd"
      grep -E 'signature' /tmp/lc014.out
      grep -E 'User time|System time|Elapsed|Maximum resident' /tmp/lc014.time
    } >> "$R/run-t$n.log"
  done
done

echo '== signature matrix (all rounds, all variants) =='
{
  echo "\$ grep -H signature results/run-t*.log"
  grep -H signature "$R"/run-t*.log
} > "$R/signature-matrix.log" || true
{
  echo "\$ awk -F\"signature=\" \"{print \$2}\" results/signature-matrix.log | sort -u"
  awk -F"signature=" "{print \$2}" "$R/signature-matrix.log" | sort -u
} > "$R/signature-unique.log"

echo '== summary =='
{
  echo "\$ python3 summarize.py $CYCLES"
  python3 summarize.py "$CYCLES"
} | tee "$R/summary.log"

echo '== done; results in results/ =='
ls -1 "$R"
