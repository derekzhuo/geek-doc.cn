#!/usr/bin/env bash
# 纯 RTL 探针：统计 iverilog 对同地址双 NBA 写的生效方分布与逐拍相位
set -euo pipefail

iverilog -g2012 -o sim_winner.vvp mem_conflict.v tb_winner.v
vvp sim_winner.vvp
