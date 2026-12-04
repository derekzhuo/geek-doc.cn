#!/usr/bin/env bash
# 证据采集：全层次/接口层/关键状态三组波形配置的构建成本、五轮运行墙钟、
# VCD 文件量与信号可见性，以及同一预设故障在三组配置下的诊断结果。
set -euo pipefail
cd "$(dirname "$0")"

CYCLES=500000
ROUNDS=5
R=results
mkdir -p "$R" waves
rm -f waves/*.vcd

echo '== environment =='
{
  date -u +'date_utc=%Y-%m-%dT%H:%M:%SZ'
  uname -a
  echo "nproc=$(nproc)"
  verilator --version
  g++ --version | head -1
  grep -m1 'model name' /proc/cpuinfo
} > "$R/env.log"

echo '== clean build each trace config =='
for c in full iface state; do
  rm -rf obj/$c sim-$c
  {
    echo "\$ make sim-$c"
    /usr/bin/time -v -o "$R/build-$c.time" make sim-$c
    grep -E 'wall clock|Maximum resident' "$R/build-$c.time"
  } > "$R/build-$c.log" 2>&1
done

echo '== runtime: 5 rounds each config (VCD rewritten every round) =='
for c in full iface state; do
  : > "$R/run-$c.log"
  cmd="./sim-$c --cycles $CYCLES --vcd waves/$c.vcd"
  for i in $(seq 1 "$ROUNDS"); do
    /usr/bin/time -v -o /tmp/lc016.time ./sim-$c --cycles "$CYCLES" --vcd "waves/$c.vcd" > /tmp/lc016.out
    {
      echo "--- round $i ---"
      echo "\$ $cmd"
      cat /tmp/lc016.out
      grep -E 'User time|System time|Elapsed|Maximum resident' /tmp/lc016.time
    } >> "$R/run-$c.log"
  done
done

echo '== vcd size and signal counts =='
{
  echo '$ ls -l waves/*.vcd && grep -c "\$var" each'
  ls -l waves/*.vcd
  for c in full iface state; do
    printf '%s vars=' "$c"
    grep -c '\$var' "waves/$c.vcd" || true
  done
} > "$R/vcd-stats.log" 2>&1

echo '== signal visibility matrix (root-cause and key-state signals) =='
{
  echo '$ for sig in carry_chain fault_fire s2_exec acc fsm_state cycle_cnt; do presence in each vcd; done'
  for sig in carry_chain fault_fire s2_exec s1_fetch acc acc_dbg fsm_state cycle_cnt fetched_data; do
    row="$sig"
    for c in full iface state; do
      if grep -q "[[:space:]]$sig[[:space:]]" "waves/$c.vcd"; then row="$row  $c=yes"; else row="$row  $c=no "; fi
    done
    echo "$row"
  done
} > "$R/visibility.log" 2>&1

echo '== fault diagnosis summary across configs =='
{
  echo '$ grep -H "mismatches" results/run-*.log (first occurrence each)'
  for c in full iface state; do
    grep -m1 mismatches "$R/run-$c.log" | sed "s|^|$c: |"
  done
} > "$R/diagnosis.log" 2>&1

echo '== done; results in results/ =='
ls -1 "$R"
