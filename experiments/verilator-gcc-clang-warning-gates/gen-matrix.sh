#!/usr/bin/env bash
# 从 stage-logs/ 的真实日志提取诊断矩阵，禁止手写诊断文本。
set -u
cd "$(dirname "$0")"

LOG=stage-logs
OUT=matrix.tsv

exit_of() {
    sed -n 's/^# exit_code: //p' "$1" | tail -1
}
first_warning() {
    grep -m1 -E 'warning:' "$1" | sed 's/[[:space:]]\+/ /g' | tr '\t' ' '
}
werror_rc() {
    sed -n 's/^# exit_code: //p' "$1" | tail -1
}

WARN_FLAGS="-std=gnu++17 -Wall -Wextra -Wsign-conversion"

{
    printf 'issue_category\tverilator_layer\tgxx_diagnostic\tgxx_flags\tgxx_exit_code\tclang_diagnostic\tclang_flags\tclang_exit_code\tminimal_fix\n'

    # ① 未使用信号：纯 RTL 层，两个 C++ 编译器均不可见
    v_exit=$(exit_of "$LOG/verilator-broken.log")
    v_unused=$(grep -oE '%Warning-UNUSEDSIGNAL' "$LOG/verilator-broken.log" | sort -u | sed 's/%Warning-//' | paste -sd, -)
    printf 'unused-signal\tVerilator %s (lint -Wall exit %s)\tn/a (RTL-only, no C++ diagnostic)\t-\t-\tn/a (RTL-only, no C++ diagnostic)\t-\t-\tconsume the port in logic (fixed drives high_data enable with strobe_in) or remove the dangling port\n' \
        "$v_unused" "$v_exit"

    # ② 位宽截断：纯 RTL 层
    v_width=$(grep -oE '%Warning-WIDTHTRUNC' "$LOG/verilator-broken.log" | sort -u | sed 's/%Warning-//' | paste -sd, -)
    printf 'width-truncation\tVerilator %s (lint -Wall exit %s)\tn/a (RTL-only, no C++ diagnostic)\t-\t-\tn/a (RTL-only, no C++ diagnostic)\t-\t-\texplicit bit select wide_data[7:0] keeps the same low-byte result without implicit truncation\n' \
        "$v_width" "$v_exit"

    # ③ DPI 有符号/无符号转换：Verilator 不可见，两个 C++ 编译器各自报 -Wsign-conversion
    g_warn=$(first_warning "$LOG/dpi-broken-g.log")
    c_warn=$(first_warning "$LOG/dpi-broken-clang.log")
    g_rc=$(exit_of "$LOG/dpi-broken-g.log")
    c_rc=$(exit_of "$LOG/dpi-broken-clang.log")
    g_we=$(werror_rc "$LOG/dpi-werror-broken-g.log")
    c_we=$(werror_rc "$LOG/dpi-werror-broken-clang.log")
    printf 'dpi-sign-conversion\tno Verilator diagnostic (type crossing hidden inside DPI boundary)\t%s | -Werror gate exit %s\t%s\t%s\t%s | -Werror gate exit %s\t%s\t%s\texplicit static_cast via int32_t with 0xFF mask so the bit pattern is preserved and the sign change is intentional\n' \
        "$g_warn" "$g_we" "$WARN_FLAGS" "$g_rc" \
        "$c_warn" "$c_we" "$WARN_FLAGS" "$c_rc"
} > "$OUT"

cat "$OUT"
