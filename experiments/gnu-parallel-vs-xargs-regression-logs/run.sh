#!/usr/bin/env bash
# xargs 与 GNU parallel 包装同一批混合回归（成功/失败/超时）的对照流水线。
# 全部结论落在 stage-logs/ 的原始日志里，matrix.tsv 由 gen-matrix.sh 机械提取。
# 在 geek-eda:ccache 容器内执行；parallel 缺失时一次性 apt 引导（--rm 容器不持久化）。
set -u
set -o pipefail

ROOT=$(cd "$(dirname "$0")" && pwd)
cd "$ROOT"

IMAGE_NAME="${IMAGE_NAME:-geek-eda:ccache}"
JOBS=4
ALL=(t01_alpha t02_bravo t03_charlie t04_delta t05_echo t06_foxtrot t07_golf t08_hotel t09_fail t10_timeout)
OK=(t01_alpha t02_bravo t03_charlie t04_delta t05_echo t06_foxtrot t07_golf t08_hotel)

mkdir -p stage-logs work
exec > >(tee run1.log) 2>&1
echo '$ bash run.sh   # inside container, fixed parallelism -P4 / -j4'

# ---------- GNU parallel 自检与一次性引导 ----------
PARALLEL_BOOTSTRAP="preinstalled"
if ! command -v parallel >/dev/null 2>&1; then
    echo '$ command -v parallel || (apt-get -qq update && apt-get install -y -qq parallel)'
    PARALLEL_BOOTSTRAP="apt-get install parallel (one-shot, ephemeral --rm container)"
    apt-get -qq update && apt-get install -y -qq parallel
fi

# 可重复运行：清理本地产物，stage-logs 全量重建
echo '$ rm -rf work stage-logs matrix.tsv && mkdir -p stage-logs work/pertest-xargs work/parallel-results'
rm -rf work stage-logs matrix.tsv
mkdir -p stage-logs work/pertest-xargs work/parallel-results

# ---------- 环境块 ----------
{
    echo '$ # environment block'
    echo "# image: ${IMAGE_NAME}"
    echo "# date_utc: $(date -u +%Y-%m-%dT%H:%M:%SZ)"
    echo "# parallel_bootstrap: ${PARALLEL_BOOTSTRAP}"
    echo '# --- parallel --version ---'
    parallel --version 2>&1
    echo '# --- xargs --version ---'
    xargs --version
    echo '# --- bash --version ---'
    bash --version | head -1
    echo '# --- timeout --version ---'
    timeout --version
    echo '# --- nproc ---'
    nproc
    echo '# --- uname -a ---'
    uname -a
} > stage-logs/env.log 2>&1
cat stage-logs/env.log

# ---------- 帮助文本留档（能力面证据） ----------
{
    echo '$ xargs --help'
    xargs --help
} > stage-logs/xargs-help.log

{
    echo '$ parallel --help'
    parallel --help
    echo '$ man parallel 2>/dev/null | grep -E -- "--joblog|--resume|--results" | head -20'
    if ! man parallel 2>/dev/null | sed 's/.\x08//g' | grep -E -- '--joblog|--resume|--results' | head -20 > work/man-opts.txt; then
        echo "# man page unavailable on this image" > work/man-opts.txt
    fi
    if [[ ! -s work/man-opts.txt ]]; then
        echo "# man page unavailable on this image; capability proven by joblog/results artifacts in this run" > work/man-opts.txt
    fi
    cat work/man-opts.txt
} > stage-logs/parallel-help.log

# ---------- 轨道 A：xargs 混合批（含失败 t09 与超时 t10） ----------
echo "$ printf '%s\\n' ${ALL[*]} | xargs -P4 -I{} bash tests/{}.sh"
: > work/trace-xargs.tsv
RUN_TRACE=work/trace-xargs.tsv bash -c 'printf "%s\n" "$@" | xargs -P4 -I{} bash tests/{}.sh' _ "${ALL[@]}" \
    > work/xargs-mixed.out 2>&1
rc_xargs_mixed=$?
{
    echo "$ printf '%s\n' ${ALL[*]} | xargs -P4 -I{} bash tests/{}.sh"
    echo "# outer_exit_code: ${rc_xargs_mixed}"
    echo '# --- combined stdout+stderr; MARK lines of different cases interleave ---'
    cat work/xargs-mixed.out
} > stage-logs/xargs-mixed.log

{
    echo '$ grep MARK work/xargs-mixed.out | head -12   # adjacent lines belong to different cases'
    grep MARK work/xargs-mixed.out | head -12
    echo '$ awk -f marker-switch count over work/xargs-mixed.out'
    awk '{ for (i = 1; i <= NF; i++) if ($i == "MARK") { c = $(i+1); if (prev != "" && c != prev) sw++; prev = c } }
         END { printf "marker_switches=%d\n", sw }' work/xargs-mixed.out
} > stage-logs/interleave-xargs.log

# ---------- 轨道 A 公平基线：shell 重定向逐测试日志（xargs 无内建 joblog/results） ----------
echo "$ printf '%s\\n' ${ALL[*]} | xargs -P4 -I{} bash -c 'bash tests/\$1.sh >work/pertest-xargs/\$1.log 2>&1' _ {}"
printf '%s\n' "${ALL[@]}" \
    | xargs -P4 -I{} bash -c 'bash "tests/$1.sh" > "work/pertest-xargs/$1.log" 2>&1' _ {}
rc_xargs_redirect=$?
{
    echo "$ printf '%s\n' ${ALL[*]} | xargs -P4 -I{} bash -c 'bash tests/\$1.sh >work/pertest-xargs/\$1.log 2>&1' _ {}"
    echo "# outer_exit_code: ${rc_xargs_redirect}"
    echo '$ find work/pertest-xargs -type f | sort'
    find work/pertest-xargs -type f | sort
    echo '$ for f in work/pertest-xargs/*.log; do b=$(basename "$f" .log); echo "$f own=$(grep -c MARK $f) foreign=$(awk -v name="$b" "\$2 != name { n++ } END { print n+0 }" "$f")"; done'
    for f in work/pertest-xargs/*.log; do
        b=$(basename "$f" .log)
        own=$(grep -c MARK "$f")
        foreign=$(awk -v name="$b" '$2 != name { n++ } END { print n+0 }' "$f")
        echo "$f own=${own} foreign=${foreign}"
    done
} > stage-logs/pertest-xargs.log

# ---------- 轨道 B：GNU parallel 混合批，默认 --group + joblog + results ----------
rm -f work/joblog-run1.tsv work/parallel-results -r
: > work/trace-parallel.tsv
echo "$ RUN_TRACE=work/trace-parallel.tsv parallel -j4 --group --joblog work/joblog-run1.tsv --env RUN_TRACE bash tests/{}.sh ::: ${ALL[*]}"
RUN_TRACE=work/trace-parallel.tsv parallel -j4 --group \
    --joblog work/joblog-run1.tsv --env RUN_TRACE \
    bash tests/{}.sh ::: "${ALL[@]}" > work/parallel-mixed.out 2>&1
rc_parallel_mixed=$?
cp work/joblog-run1.tsv stage-logs/joblog-run1.tsv
{
    echo "$ RUN_TRACE=work/trace-parallel.tsv parallel -j4 --group --joblog work/joblog-run1.tsv --env RUN_TRACE bash tests/{}.sh ::: ${ALL[*]}"
    echo "# outer_exit_code: ${rc_parallel_mixed}"
    echo '# --group (default): each job output is buffered and printed as one contiguous block'
    cat work/parallel-mixed.out
} > stage-logs/parallel-mixed.log

{
    echo '$ grep MARK work/parallel-mixed.out | head -12'
    grep MARK work/parallel-mixed.out | head -12
    echo '$ awk contiguous-block count over work/parallel-mixed.out (expect 10 blocks = 10 jobs)'
    awk '{ for (i = 1; i <= NF; i++) if ($i == "MARK") { c = $(i+1); if (c != prev) { blocks++; printf "block%d=%s\n", blocks, c; prev = c } } }
         END { printf "contiguous_blocks=%d\n", blocks }' work/parallel-mixed.out
} > stage-logs/grouped-parallel.log

# ---------- 轨道 B：--resume-failed 二次执行，只重跑失败/超时作业 ----------
echo "$ RUN_TRACE=work/trace-parallel.tsv parallel -j4 --resume-failed --joblog work/joblog-run1.tsv --env RUN_TRACE bash tests/{}.sh ::: ${ALL[*]}"
RUN_TRACE=work/trace-parallel.tsv parallel -j4 --resume-failed \
    --joblog work/joblog-run1.tsv --env RUN_TRACE \
    bash tests/{}.sh ::: "${ALL[@]}" > work/parallel-resume.out 2>&1
rc_resume=$?
cp work/joblog-run1.tsv stage-logs/joblog-after-resume.tsv
{
    echo "$ parallel -j4 --resume-failed --joblog work/joblog-run1.tsv bash tests/{}.sh ::: ${ALL[*]}"
    echo "# outer_exit_code: ${rc_resume}"
    echo '# --- second run stdout: only rerun jobs print anything ---'
    cat work/parallel-resume.out
    echo '# --- joblog after resume (new block appended for rerun jobs only) ---'
    cat stage-logs/joblog-after-resume.tsv
    echo '$ cut -f1 work/trace-parallel.tsv | sort | uniq -c   # per-case execution count across both runs'
    cut -f1 work/trace-parallel.tsv | sort | uniq -c
} > stage-logs/resume-evidence.log
{
    echo '$ # RUN_TRACE: one append per real test execution (case <tab> utc timestamp)'
    cat work/trace-parallel.tsv
} > stage-logs/parallel-run-trace.log

# ---------- 轨道 B：--results 逐测试日志目录结构（全成功子集，避免与 resume 计数耦合） ----------
rm -rf work/parallel-results work/joblog-results.tsv
parallel -j4 --joblog work/joblog-results.tsv --results work/parallel-results \
    bash tests/{}.sh ::: "${OK[@]}" > work/parallel-results.out 2>&1
rc_results=$?
{
    echo "$ parallel -j4 --joblog work/joblog-results.tsv --results work/parallel-results bash tests/{}.sh ::: ${OK[*]}"
    echo "# outer_exit_code: ${rc_results}"
    echo '$ find work/parallel-results -type f | sort'
    find work/parallel-results -type f | sort
    echo "$ find work/parallel-results -type f -name stdout | wc -l"
    find work/parallel-results -type f -name stdout | wc -l
    echo "$ find work/parallel-results -type f -name stderr | wc -l"
    find work/parallel-results -type f -name stderr | wc -l
} > stage-logs/parallel-results-tree.log

# ---------- 阴性对照：全成功批次两轨都退出 0 ----------
printf '%s\n' "${OK[@]}" | xargs -P4 -I{} bash tests/{}.sh > work/xargs-ok.out 2>&1
rc_xargs_ok=$?
{
    echo "$ printf '%s\n' ${OK[*]} | xargs -P4 -I{} bash tests/{}.sh"
    echo "# outer_exit_code: ${rc_xargs_ok}"
    echo '$ grep -o "MARK t[0-9][0-9]*" work/xargs-ok.out | sort -u'
    grep -o 'MARK t[0-9][0-9]*' work/xargs-ok.out | sort -u
} > stage-logs/all-success-xargs.log

parallel -j4 --joblog work/joblog-ok.tsv bash tests/{}.sh ::: "${OK[@]}" > work/parallel-ok.out 2>&1
rc_parallel_ok=$?
cp work/joblog-ok.tsv stage-logs/joblog-ok.tsv
{
    echo "$ parallel -j4 --joblog work/joblog-ok.tsv bash tests/{}.sh ::: ${OK[*]}"
    echo "# outer_exit_code: ${rc_parallel_ok}"
    echo '$ grep -o "MARK t[0-9][0-9]*" work/parallel-ok.out | sort -u'
    grep -o 'MARK t[0-9][0-9]*' work/parallel-ok.out | sort -u
    echo '# --- all-success joblog ---'
    cat stage-logs/joblog-ok.tsv
} > stage-logs/all-success-parallel.log

# ---------- 外层退出码汇总（人读，机器核验走各 stage 日志） ----------
{
    echo '$ # outer exit codes measured in this pipeline run'
    echo "xargs_mixed=${rc_xargs_mixed}"
    echo "xargs_redirect=${rc_xargs_redirect}"
    echo "xargs_all_success=${rc_xargs_ok}"
    echo "parallel_mixed=${rc_parallel_mixed}"
    echo "parallel_resume_failed=${rc_resume}"
    echo "parallel_all_success=${rc_parallel_ok}"
    echo '# reference: GNU xargs 123 = one or more invocations exited non-zero'
    echo '# reference: GNU parallel exit status = number of failed jobs (here 2: t09 exit 3 + t10 exit 124)'
} > stage-logs/exit-codes.log
cat stage-logs/exit-codes.log

# ---------- 对照矩阵 ----------
echo '$ bash gen-matrix.sh'
bash gen-matrix.sh
cp matrix.tsv stage-logs/matrix.tsv

# ---------- 机械断言 ----------
echo '$ bash verify.sh'
bash verify.sh 2>&1 | tee stage-logs/verify.log
