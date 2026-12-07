#!/usr/bin/env bash
# 显式指定 top 的层次审计：参数化派生、stat、select 清单一次导出
set -euo pipefail

yosys -p "
read_verilog delay_reg.v top.v orphan.v
hierarchy -top top
stat
select -list
"
