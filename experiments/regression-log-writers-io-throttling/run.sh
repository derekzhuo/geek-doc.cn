#!/usr/bin/env bash
# 容器内全流程矩阵：并行度 {1,4,8} × 写模式 {nolog,buffered,batchsync,line,linewrite}
# × 日志条数 {1k,8k,64k}（nolog 不产生日志，只按并行度跑）。
# 所有 IO 落在容器原生 overlayfs 的 /tmp 下（共享挂载 /work 的 IO 不进
# /proc/diskstats，且语义与真实服务器不同）；结果最后复制回挂载目录。
set -euo pipefail
cd "$(dirname "$0")"
ROOT="$(pwd -P)"

ROUNDS="${ROUNDS:-3}"
OUTDIR="${OUTDIR:-results}"
MODES="${MODES:-nolog,buffered,batchsync,line,linewrite}"
WORKERS="${WORKERS:-1 4 8}"
LINES="${LINES:-1000 8000 64000}"
DISK="${DISK:-vda}"
IFS=',' read -r -a MODE_SET <<< "$MODES"
IFS=' ' read -r -a WORKERS_SET <<< "$WORKERS"
IFS=' ' read -r -a LINES_SET <<< "$LINES"
[[ -n "$OUTDIR" ]] || {
    echo "invalid empty OUTDIR" >&2
    exit 2
}
OUTDIR_ABS="$(realpath -m -- "$OUTDIR")"
case "$OUTDIR_ABS" in
    "$ROOT"/*) ;;
    *)
        echo "OUTDIR must stay inside $ROOT: $OUTDIR" >&2
        exit 2
        ;;
esac

WORKDIR="/tmp/lc038-io-$$"
mkdir -p "$WORKDIR/logs" "$WORKDIR/results"
trap 'rm -rf "$WORKDIR"' EXIT

echo "== [1/3] build (g++ $(g++ --version | awk 'NR==1 {print $NF}')) =="
make all
awk -v d="$DISK" '$3==d && NF>=11 {found=1} END {exit !found}' /proc/diskstats || {
    echo "disk $DISK not found in /proc/diskstats; set DISK to the target block device" >&2
    exit 2
}
{
    echo "date_utc=$(date -u +%Y-%m-%dT%H:%M:%SZ)"
    echo "invocation=ROUNDS=$ROUNDS OUTDIR=$OUTDIR MODES=$MODES WORKERS=$WORKERS LINES=$LINES DISK=$DISK"
    uname -srmo
    g++ --version | head -1
    vmstat -V | head -1
    . /etc/os-release && echo "os=$PRETTY_NAME"
    echo "nproc=$(nproc)"
    df -T /tmp | tail -1
} > "$WORKDIR/results/env.txt"

RUNS="$WORKDIR/results/runs.tsv"
DISKT="$WORKDIR/results/disk.tsv"
printf 'round\tmode\tlines\tworkers\twid\twall_ms\tcpu_ms\twrites\tbytes\tchecksum\temitted\n' > "$RUNS"
printf 'round\tmode\tlines\tworkers\tdisk_writes\tdisk_sectors\tdisk_ms\twa_avg\n' > "$DISKT"

# 取目标盘一行 diskstats：写完成数(字段8)、写扇区(10)、写毫秒(11)
disk_snapshot() {
    awk -v d="$DISK" '$3==d {print $8, $10, $11}' /proc/diskstats
}

run_group() {
    local round="$1" mode="$2" lines="$3" workers="$4"
    local logdir="$WORKDIR/logs/${mode}-${lines}-w${workers}-r${round}"
    mkdir -p "$logdir"
    local before after wa_log wa_avg
    before="$(disk_snapshot)"
    wa_log="$WORKDIR/results/vmstat-${mode}-${lines}-w${workers}-r${round}.log"
    vmstat 1 > "$wa_log" &
    local vmpid=$!
    local pids=() i
    for ((i = 0; i < workers; i++)); do
        if [[ "$mode" == "nolog" ]]; then
            bin/worker mode=nolog lines=0 wid="$i" 2>>"$WORKDIR/worker.err" \
                | awk -v r="$round" -v m="$mode" -v l="$lines" -v w="$workers" \
                    '{print r"\t"m"\t"l"\t"w"\t"$0}' >> "$RUNS" &
        else
            bin/worker mode="$mode" lines="$lines" wid="$i" \
                out="$logdir/worker-$i.log" 2>>"$WORKDIR/worker.err" \
                | awk -v r="$round" -v m="$mode" -v l="$lines" -v w="$workers" \
                    '{print r"\t"m"\t"l"\t"w"\t"$0}' >> "$RUNS" &
        fi
        pids+=($!)
    done
    for p in "${pids[@]}"; do wait "$p"; done
    kill "$vmpid" 2>/dev/null || true
    wait "$vmpid" 2>/dev/null || true
    after="$(disk_snapshot)"
    # wa 是 vmstat 第 16 列；前两行是表头，第三行是开机以来均值，均跳过。
    # 只对真正的间隔样本取平均；不足一个采样间隔时记 NA，不能写成 0。
    wa_avg=$(awk 'NR>3 {sum+=$16; n++} END {printf (n?"%.2f":"NA"), (n?sum/n:0)}' "$wa_log")
    awk -v b="$before" -v a="$after" -v r="$round" -v m="$mode" \
        -v l="$lines" -v w="$workers" -v wa="$wa_avg" \
        'BEGIN {split(b,B," "); split(a,A," ");
         printf "%s\t%s\t%s\t%s\t%d\t%d\t%d\t%s\n",
           r,m,l,w,A[1]-B[1],A[2]-B[2],A[3]-B[3],wa}' >> "$DISKT"
}

echo "== [2/3] matrix: workers x mode x lines, $ROUNDS rounds =="
for ((r = 1; r <= ROUNDS; r++)); do
    for w in "${WORKERS_SET[@]}"; do
        for mode in "${MODE_SET[@]}"; do
            if [[ "$mode" == "nolog" ]]; then
                run_group "$r" nolog 0 "$w"
            else
                for l in "${LINES_SET[@]}"; do
                    run_group "$r" "$mode" "$l" "$w"
                done
            fi
        done
    done
done

echo "== [3/3] integrity check (line count + seq continuity) =="
VERIFY="$WORKDIR/results/verify.txt"
: > "$VERIFY"
fail=0
while IFS= read -r f; do
    got=$(wc -l < "$f")
    mode=$(awk -F/ '{for(i=1;i<=NF;i++) if($i ~ /^(buffered|batchsync|line|linewrite)-/) {sub(/-.*/,"",$i); print $i}}' <<< "$f")
    lines=$(awk -F/ '{for(i=1;i<=NF;i++) if($i ~ /^(buffered|batchsync|line|linewrite)-/) {split($i,a,"-"); print a[2]}}' <<< "$f")
    base="${f##*/}"
    wid="${base#worker-}"; wid="${wid%.log}"
    expect=$(awk -F'\t' -v m="$mode" -v l="$lines" -v w="$wid" \
        '$2==m && $3==l && $5==w {print $3; exit}' "$RUNS")
    badseq=$(awk -F'[= ]' '{if ($2 != NR-1) bad++} END {print bad+0}' "$f")
    badlen=$(awk 'length($0) != 67 {bad++} END {print bad+0}' "$f")
    if [[ "$got" == "$expect" && "$badseq" == "0" && "$badlen" == "0" ]]; then
        echo "OK $mode wid=$wid lines=$got seq_continuous fixed_68B_record" >> "$VERIFY"
    else
        echo "FAIL $mode wid=$wid got=$got expect=$expect badseq=$badseq badlen=$badlen" >> "$VERIFY"
        fail=1
    fi
done < <(find "$WORKDIR/logs" -name 'worker-*.log' | sort)
badchecksums=$(awk -F'\t' 'NR>1 {key=$1 "\t" $5; if (!(key in first)) first[key]=$10; else if (first[key] != $10) bad++} END {print bad+0}' "$RUNS")
if [[ "$badchecksums" == "0" ]]; then
    echo "OK checksums identical across all modes for each round/wid" >> "$VERIFY"
else
    echo "FAIL inconsistent checksums count=$badchecksums" >> "$VERIFY"
    fail=1
fi
rm -rf "$OUTDIR_ABS"
mkdir -p "$OUTDIR_ABS"
cp -R "$WORKDIR/results/." "$OUTDIR_ABS/"
if [[ "$fail" == 0 ]]; then
    echo "VERIFY ALL-OK $(grep -c '^OK .*seq_continuous' "$VERIFY") files + checksum consistency"
else
    echo "VERIFY FAIL"; cat "$VERIFY"; exit 1
fi
bash tools/aggregate.sh "$OUTDIR_ABS"
echo "ALL DONE rows=$(($(wc -l < "$RUNS") - 1)) outdir=$OUTDIR_ABS"
