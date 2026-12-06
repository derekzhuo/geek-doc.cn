#!/usr/bin/env bash
# 对 stage-logs/ 与 matrix.tsv 做机械断言，不依赖任何内存中的运行状态。
set -u
cd "$(dirname "$0")"

LOG=stage-logs
fails=0
checks=0

check() {
    local desc=$1; shift
    checks=$((checks + 1))
    if "$@"; then
        echo "[PASS] ${desc}"
    else
        echo "[FAIL] ${desc}"
        fails=$((fails + 1))
    fi
}

exit_code_of() {
    sed -n 's/^# exit_code: //p' "$1" | tail -1
}
compiler_warning_count() {
    # 只数 C++ 编译器警告，排除 Verilator 自己的 %Warning 行
    grep -E 'warning:' "$1" | grep -vc '%Warning' || true
}

# ---- 环境版本已记录 ----
check "env log records Verilator 5.020"      grep -q "Verilator 5.020" "$LOG/env.log"
check "env log records g++ 13.3.0"           grep -q "13.3.0" "$LOG/env.log"
check "env log records clang 18.1.3"         grep -q "18.1.3" "$LOG/env.log"

# ---- 层 1：broken 必须命中两类 Verilator 诊断且非零退出 ----
check "broken lint hits UNUSEDSIGNAL"        grep -q "%Warning-UNUSEDSIGNAL" "$LOG/verilator-broken.log"
check "broken lint hits WIDTHTRUNC"          grep -q "%Warning-WIDTHTRUNC" "$LOG/verilator-broken.log"
check "broken lint exits non-zero"           test "$(exit_code_of "$LOG/verilator-broken.log")" -ne 0
for v in fixed clean; do
    check "${v} lint has zero Verilator warnings" test ! -s <(grep '%Warning' "$LOG/verilator-${v}.log")
    check "${v} lint exits zero"                 test "$(exit_code_of "$LOG/verilator-${v}.log")" -eq 0
done

# ---- 层 2：broken DPI 在两个编译器下都命中 sign-conversion，普通模式警告但不致命 ----
for tag in g clang; do
    check "broken dpi ${tag} hits -Wsign-conversion" grep -q "\[-Wsign-conversion\]" "$LOG/dpi-broken-${tag}.log"
    check "broken dpi ${tag} normal build exits 0"   test "$(exit_code_of "$LOG/dpi-broken-${tag}.log")" -eq 0
    check "broken dpi ${tag} -Werror gate fails"     test "$(exit_code_of "$LOG/dpi-werror-broken-${tag}.log")" -ne 0
    check "broken dpi ${tag} -Werror logs error"     grep -q "error:" "$LOG/dpi-werror-broken-${tag}.log"
    for v in fixed clean; do
        check "${v} dpi ${tag} zero compiler warnings" test "$(compiler_warning_count "$LOG/dpi-${v}-${tag}.log")" -eq 0
        check "${v} dpi ${tag} exits zero"              test "$(exit_code_of "$LOG/dpi-${v}-${tag}.log")" -eq 0
    done
done

# ---- 模型链接与仿真：六个组合全部 make/sim 成功，且无 C++ 编译器警告 ----
for v in broken fixed clean; do
    for tag in g clang; do
        check "model ${v} ${tag} make exits zero"  test "$(sed -n 's/^# make_exit_code: //p' "$LOG/model-${v}-${tag}.log")" -eq 0
        check "model ${v} ${tag} sim exits zero"   test "$(sed -n 's/^# sim_exit_code: //p' "$LOG/model-${v}-${tag}.log")" -eq 0
        check "model ${v} ${tag} no C++ warnings"  test "$(compiler_warning_count "$LOG/model-${v}-${tag}.log")" -eq 0
    done
done

# ---- 矩阵产物 ----
check "matrix.tsv has header plus three issue rows" test "$(wc -l < matrix.tsv)" -eq 4
check "matrix covers all three issue categories" bash -c '
    for k in unused-signal width-truncation dpi-sign-conversion; do
        grep -q "^${k}" matrix.tsv || exit 1
    done'

echo "---- checks=${checks} failures=${fails} ----"
if [[ "${fails}" -eq 0 ]]; then
    echo "VERIFY ALL-OK"
    exit 0
fi
echo "VERIFY FAILED"
exit 1
