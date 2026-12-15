#!/usr/bin/env bash
# 把指定结果目录的 runs.tsv（逐 worker 行）与 disk.tsv（逐组块设备增量）
# 汇总成 summary.tsv：每个 round/mode/lines/workers 组合一行，
# 墙钟与 CPU 时间取组内 worker 的中位数/最大值，块设备与 wa 直接关联。
set -euo pipefail
cd "$(dirname "$0")/.."
RESULT_DIR="${1:-results}"

awk -F'\t' '
NR==FNR { disk[$1"\t"$2"\t"$3"\t"$4]=$5"\t"$6"\t"$7"\t"$8; next }
FNR==1 { next }
{
  key=$1"\t"$2"\t"$3"\t"$4
  wall[key]=wall[key] (wall[key]==""?"":",") $6
  cpu[key]=cpu[key] (cpu[key]==""?"":",") $7
  writes[key]+=$8; bytes[key]+=$9
  lps[key]=lps[key] (lps[key]==""?"":",") ($11 * 1000 / $6)
  mibs[key]=mibs[key] (mibs[key]==""?"":",") ($9 * 1000 / $6 / 1048576)
  keys[key]=1
}
function median(list,   n,a,i,j,t) {
  n=split(list,a,",")
  for (i=1;i<=n;i++) for (j=i+1;j<=n;j++) if (a[j]<a[i]) { t=a[i]; a[i]=a[j]; a[j]=t }
  return (n%2)? a[(n+1)/2] : (a[n/2]+a[n/2+1])/2
}
function maxv(list,   n,a,i,m) {
  n=split(list,a,","); m=a[1]
  for (i=2;i<=n;i++) if (a[i]>m) m=a[i]
  return m
}
END {
  print "round\tmode\tlines\tworkers\twall_median_ms\twall_max_ms\tcpu_median_ms\twrites\tbytes\tdisk_writes\tdisk_sectors\tdisk_ms\twa_avg\tlines_per_s_median\tmib_per_s_median"
  for (k in keys) {
    split(k, kk, "\t")
    printf "%s\t%.0f\t%.0f\t%.1f\t%d\t%d\t%s\t%.1f\t%.3f\n",
      k, median(wall[k]), maxv(wall[k]), median(cpu[k]),
      writes[k], bytes[k], disk[k], median(lps[k]), median(mibs[k])
  }
}' "$RESULT_DIR/disk.tsv" "$RESULT_DIR/runs.tsv" | (read -r header; echo "$header"; sort) > "$RESULT_DIR/summary.tsv"

echo "written $RESULT_DIR/summary.tsv ($(($(wc -l < "$RESULT_DIR/summary.tsv") - 1)) groups)"
