#!/usr/bin/env bash
# 导出冲突写设计经 memory_share 合并后的写口仲裁逻辑
set -euo pipefail

yosys -q -p "
read_verilog mem_conflict.v
hierarchy -top mem_conflict
proc
opt
memory_share
write_verilog -noattr merged_debug.v
"

echo "===== 合并后单写口的使能与数据仲裁 ====="
grep -E "memwr|assign" merged_debug.v | grep -vE "assign q ="
rm -f merged_debug.v
