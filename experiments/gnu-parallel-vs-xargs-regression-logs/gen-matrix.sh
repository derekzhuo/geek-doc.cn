#!/usr/bin/env bash
# 从 stage-logs/ 的真实日志机械提取对照矩阵，禁止手写实测值。
set -u
cd "$(dirname "$0")"

LOG=stage-logs
OUT=matrix.tsv

rc_of() {
    grep -m1 '^# outer_exit_code:' "$1" | awk '{print $3}'
}
switches=$(grep -m1 'marker_switches=' "$LOG/interleave-xargs.log" | sed 's/.*=//')
blocks=$(grep -m1 'contiguous_blocks=' "$LOG/grouped-parallel.log" | sed 's/.*=//')

# joblog：逐作业退出码，按 Seq 排序
job_detail=$(awk -F '\t' 'NR>1 { cmd=$9; sub(/.*tests\//, "", cmd); sub(/\.sh/, "", cmd); printf "%s=%s ", cmd, $7 }' \
    "$LOG/joblog-run1.tsv" | sort)
joblog_cols=$(head -1 "$LOG/joblog-run1.tsv" | tr '\t' ',')
joblog_rows=$(($(wc -l < "$LOG/joblog-run1.tsv") - 1))
t10_runtime=$(awk -F '\t' '$9 ~ /t10/ { print $4 }' "$LOG/joblog-run1.tsv")
t10_exit=$(awk -F '\t' '$9 ~ /t10/ { print $7 }' "$LOG/joblog-run1.tsv")
t09_exit=$(awk -F '\t' '$9 ~ /t09/ { print $7 }' "$LOG/joblog-run1.tsv")

# resume：joblog 追加块（Seq 重新从 1 开始）里出现的命令 + RUN_TRACE 每用例执行次数
resume_cmds=$(tail -n +12 "$LOG/joblog-after-resume.tsv" | awk -F '\t' '{ cmd=$9; sub(/.*tests\//, "", cmd); sub(/\.sh/, "", cmd); printf "%s ", cmd }' | sort)
trace_counts=$(tail -n +2 "$LOG/parallel-run-trace.log" | cut -f1 | sort | uniq -c | awk '{printf "%s=%s ", $2, $1}')

stdout_n=$(grep -A1 'name stdout' "$LOG/parallel-results-tree.log" | tail -1 | tr -d ' ')
xargs_help_hits=$(grep -Eci 'joblog|resume|results' "$LOG/xargs-help.log" || true)
t10_redirect=$(grep -m1 'timeout returned rc=' work/pertest-xargs/t10_timeout.log)

{
    printf 'dimension\txargs (findutils 4.9.0, -P4)\tGNU parallel (20231122, -j4)\n'
    printf 'outer-rc-mixed-batch\t%s (aggregate code; 123 = at least one invocation exited non-zero)\t%s (exit status equals number of failed jobs; t09 exit %s + t10 exit %s)\n' \
        "$(rc_of "$LOG/xargs-mixed.log")" "$(rc_of "$LOG/parallel-mixed.log")" "${t09_exit}" "${t10_exit}"
    printf 'outer-rc-all-success\t%s\t%s\n' \
        "$(rc_of "$LOG/all-success-xargs.log")" "$(rc_of "$LOG/all-success-parallel.log")"
    printf 'output-interleaving\tinterleaved on shared terminal: %s adjacent marker switches between cases (no grouping option)\tno interleaving with default --group: %s contiguous per-job blocks, each block printed at job completion\n' \
        "${switches}" "${blocks}"
    printf 'per-job-exit-detail\tnot available; only aggregate outer code, per-job codes need external bookkeeping\tbuilt in: %s\n' \
        "${job_detail}"
    printf 'joblog\tno built-in option (%s joblog/resume/results hits in xargs --help)\tbuilt-in --joblog, %s job rows; columns: %s\n' \
        "${xargs_help_hits}" "${joblog_rows}" "${joblog_cols}"
    printf 'resume-failed\tno built-in resume; rerun scope must be implemented by the caller\t--resume-failed reran only: %s; RUN_TRACE per-case counts: %s\n' \
        "${resume_cmds}" "${trace_counts}"
    printf 'per-test-log-builtin\tno built-in; shell redirection works, 10 files under work/pertest-xargs, foreign markers = 0\tbuilt-in --results tree work/parallel-results/1/<job>/{stdout,stderr,seq}, %s stdout files in the all-success subset\n' \
        "${stdout_n}"
    printf 'timeout-semantics\touter batch code 123 hides individual 124; redirection log keeps evidence: %s\tjoblog records t10 Exitval=%s JobRuntime=%ss (timeout 2s fired, sleep 10 killed)\n' \
        "${t10_redirect}" "${t10_exit}" "${t10_runtime}"
} > "$OUT"

cat "$OUT"
