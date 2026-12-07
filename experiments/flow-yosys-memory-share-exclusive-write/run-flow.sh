#!/usr/bin/env bash
# memory_share 前后对照：互斥写设计的写口数量，以及冲突写设计的合并行为
set -euo pipefail

echo "########## 场景 1：互斥写，memory_share 之前 ##########"
yosys -p "
read_verilog mem_excl.v
hierarchy -top mem_excl
proc
opt
stat
select -count t:\$memwr_v2
"

echo
echo "########## 场景 2：互斥写，memory_share 之后 ##########"
yosys -p "
read_verilog mem_excl.v
hierarchy -top mem_excl
proc
opt
memory_share
stat
select -count t:\$memwr_v2
"

echo
echo "########## 场景 3：破坏互斥（双使能独立），memory_share 之后 ##########"
yosys -p "
read_verilog mem_conflict.v
hierarchy -top mem_conflict
proc
opt
memory_share
stat
select -count t:\$memwr_v2
"
