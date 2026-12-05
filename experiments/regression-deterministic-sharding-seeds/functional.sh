#!/usr/bin/env bash
# 功能对照演示：假设 run.sh 已执行，读取 results/latest 的产物做核验展示。
set -u
cd "$(dirname "$0")"
LATEST=$(readlink results/latest)
ROOT="results/$LATEST"

echo "$ ./functional.sh"
echo
echo "# 1) 稳定 hash 分片清单（worker-0，测试 ID 升序）"
echo "$ cat $ROOT/manifests/hash-run-1/worker-0.txt"
cat "$ROOT/manifests/hash-run-1/worker-0.txt"

echo
echo "# 2) 三次 hash 运行的分片清单逐字节一致"
echo "$ diff -r $ROOT/manifests/hash-run-1 $ROOT/manifests/hash-run-3 && echo MANIFEST-STABLE"
if diff -r "$ROOT/manifests/hash-run-1" "$ROOT/manifests/hash-run-3"; then
  echo MANIFEST-STABLE
fi

echo
echo "# 3) 动态领取：前两次运行的 worker 归属对照（前 8 行）"
echo "$ paste <(cut -f1,2 $ROOT/assignments/claim-run-1.tsv) <(cut -f1,2 $ROOT/assignments/claim-run-2.tsv) | head -8"
paste <(cut -f1,2 "$ROOT/assignments/claim-run-1.tsv") \
      <(cut -f1,2 "$ROOT/assignments/claim-run-2.tsv") | head -8

echo
echo "# 4) 失败测试 7 在单进程中原样复现（退出码与签名）"
echo "$ python3 fake_sim.py --test-id 7 --out /tmp/lc029-repro; echo rc=\$?"
python3 fake_sim.py --test-id 7 --out /tmp/lc029-repro
echo "rc=$?"
rm -rf /tmp/lc029-repro

echo
echo "# 5) 不变量核验结论"
echo "$ cat $ROOT/verify.log"
cat "$ROOT/verify.log"

echo
echo "# 6) 六轮运行的 makespan 与失败集合"
echo "$ cat $ROOT/run-summary.tsv"
cat "$ROOT/run-summary.tsv"
