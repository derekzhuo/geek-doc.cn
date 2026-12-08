#!/usr/bin/env bash
# 机械核验：所有断言只依赖 stage-logs/ 与 matrix.tsv，新克隆仓库也可直接运行。
# 任一条不满足即非零退出，全部通过末行打印 VERIFY ALL-OK。
set -u
cd "$(dirname "$0")"
LOG=stage-logs

fail=0
check() {
    local desc="$1" cond="$2"
    if eval "${cond}"; then
        echo "PASS ${desc}"
    else
        echo "FAIL ${desc}"
        fail=1
    fi
}

rc_of() {
    grep -m1 '^# outer_exit_code:' "$1" | awk '{print $3}'
}

# ---- 外层退出码语义（容器内实测，不凭记忆） ----
check "xargs 混合批外层退出码为 123" "[[ '$(rc_of "$LOG/xargs-mixed.log")' == '123' ]]"
check "xargs 逐测试重定向批外层退出码仍为 123" "[[ '$(rc_of "$LOG/pertest-xargs.log")' == '123' ]]"
check "xargs 全成功批外层退出码为 0" "[[ '$(rc_of "$LOG/all-success-xargs.log")' == '0' ]]"
check "parallel 混合批外层退出码等于失败作业数 2" "[[ '$(rc_of "$LOG/parallel-mixed.log")' == '2' ]]"
check "parallel --resume-failed 外层退出码为 2（两个失败作业仍失败）" "[[ '$(rc_of "$LOG/resume-evidence.log")' == '2' ]]"
check "parallel 全成功批外层退出码为 0" "[[ '$(rc_of "$LOG/all-success-parallel.log")' == '0' ]]"

# ---- 输出交错 vs 分组 ----
switches=$(grep -m1 'marker_switches=' "$LOG/interleave-xargs.log" | sed 's/.*=//')
check "xargs 共享终端输出存在交错（marker 切换次数 >= 5，实测 ${switches}）" "[[ ${switches} -ge 5 ]]"
blocks=$(grep -m1 'contiguous_blocks=' "$LOG/grouped-parallel.log" | sed 's/.*=//')
check "parallel 默认 --group 输出为 10 个连续作业块、无交错（实测 ${blocks}）" "[[ ${blocks} -eq 10 ]]"

# ---- joblog 逐作业明细 ----
job_rows=$(($(wc -l < "$LOG/joblog-run1.tsv") - 1))
check "joblog 首次运行记录 10 个作业行（实测 ${job_rows}）" "[[ ${job_rows} -eq 10 ]]"
check "joblog 中 t09_fail 的 Exitval 为 3" "[[ $(awk -F '\t' '$9 ~ /t09/ {print $7}' "$LOG/joblog-run1.tsv") -eq 3 ]]"
check "joblog 中 t10_timeout 的 Exitval 为 124" "[[ $(awk -F '\t' '$9 ~ /t10/ {print $7}' "$LOG/joblog-run1.tsv") -eq 124 ]]"
zero_rows=$(awk -F '\t' 'NR>1 && $7 == 0' "$LOG/joblog-run1.tsv" | wc -l | tr -d ' ')
check "joblog 中 8 个成功用例 Exitval 全为 0（实测 ${zero_rows}）" "[[ ${zero_rows} -eq 8 ]]"
check "t10_timeout JobRuntime <= 4s（timeout 2s 生效，未等满 10s）" \
  "[[ $(awk -F '\t' '$9 ~ /t10/ {print ($4 <= 4)}' "$LOG/joblog-run1.tsv") == '1' ]]"
check "所有作业 Signal 列为 0（正常退出/超时杀死均无信号终止记录）" \
  "[[ $(awk -F '\t' 'NR>1 && $8 != 0' "$LOG/joblog-run1.tsv" | wc -l | tr -d ' ') -eq 0 ]]"

# ---- resume-failed 只重跑失败/超时作业 ----
resume_rows=$(($(awk 'END { print NR }' "$LOG/joblog-after-resume.tsv") - 1))
check "resume 后 joblog 共 12 个作业行（10 首跑 + 2 重跑，实测 ${resume_rows}）" "[[ ${resume_rows} -eq 12 ]]"
appended=$(tail -n +12 "$LOG/joblog-after-resume.tsv" | awk -F '\t' '{ cmd=$9; sub(/.*tests\//, "", cmd); sub(/\.sh/, "", cmd); print cmd }' | sort | paste -sd, -)
check "resume 追加块只含 t09_fail 与 t10_timeout（实测 ${appended}）" "[[ '${appended}' == 't09_fail,t10_timeout' ]]"
for t in t01_alpha t02_bravo t03_charlie t04_delta t05_echo t06_foxtrot t07_golf t08_hotel; do
    n=$(awk -v c="${t}" '$1 == c { n++ } END { print n+0 }' "$LOG/parallel-run-trace.log")
    check "RUN_TRACE 中成功用例 ${t} 仅执行 1 次（实测 ${n}）" "[[ ${n} -eq 1 ]]"
done
for t in t09_fail t10_timeout; do
    n=$(awk -v c="${t}" '$1 == c { n++ } END { print n+0 }' "$LOG/parallel-run-trace.log")
    check "RUN_TRACE 中失败用例 ${t} 执行 2 次（首跑+resume，实测 ${n}）" "[[ ${n} -eq 2 ]]"
done

# ---- 逐测试日志保活：两轨都成立，区别在内建与否 ----
so_n=$(grep -A1 'name stdout' "$LOG/parallel-results-tree.log" | tail -1 | tr -d ' ')
se_n=$(grep -A1 'name stderr' "$LOG/parallel-results-tree.log" | tail -1 | tr -d ' ')
check "parallel --results 落 8 个 stdout 文件（实测 ${so_n}）" "[[ ${so_n} -eq 8 ]]"
check "parallel --results 落 8 个 stderr 文件（实测 ${se_n}）" "[[ ${se_n} -eq 8 ]]"
foreign=$(awk '/own=/ { if ($0 ~ /foreign=0/) n++ } END { print n+0 }' "$LOG/pertest-xargs.log")
check "xargs shell 重定向 10 个逐测试日志且零串扰（foreign=0 行数 ${foreign}）" "[[ ${foreign} -eq 10 ]]"
check "xargs 混合批输出保留 t10 的 124 证据行" "grep -q 'timeout returned rc=124' '$LOG/xargs-mixed.log'"

# ---- 帮助文本能力面 ----
xhits=$(grep -Eci 'joblog|resume|results' "$LOG/xargs-help.log" || true)
check "xargs --help 无 joblog/resume/results 内建能力（命中 ${xhits}）" "[[ ${xhits} -eq 0 ]]"
check "parallel 运行证据含 --joblog 产物" "[[ -s $LOG/joblog-run1.tsv ]]"
check "parallel 运行证据含 --resume-failed 追加块" "[[ $(awk 'END { print NR }' "$LOG/joblog-after-resume.tsv") -eq 13 ]]"

# ---- 阴性对照：全成功批两轨输出完整 ----
okx=$(grep -o 'MARK t[0-9][0-9]*' "$LOG/all-success-xargs.log" | sort -u | wc -l | tr -d ' ')
okp=$(grep -o 'MARK t[0-9][0-9]*' "$LOG/all-success-parallel.log" | sort -u | wc -l | tr -d ' ')
check "全成功批 xargs 输出含 8 个用例标记（去重后 ${okx} 个）" "[[ ${okx} -eq 8 ]]"
check "全成功批 parallel 输出含 8 个用例标记（去重后 ${okp} 个）" "[[ ${okp} -eq 8 ]]"

# ---- 矩阵完整性 ----
mrows=$(wc -l < matrix.tsv | tr -d ' ')
check "matrix.tsv 含表头 + 8 个对照维度共 9 行（实测 ${mrows}）" "[[ ${mrows} -eq 9 ]]"
check "matrix.tsv 无空单元格" "[[ $(awk -F '\t' 'NF != 3 { n++ } END { print n+0 }' matrix.tsv) -eq 0 ]]"

if [[ ${fail} -eq 0 ]]; then
    echo "VERIFY ALL-OK"
    exit 0
fi
echo "VERIFY FAILED"
exit 1
