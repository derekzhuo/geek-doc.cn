#!/usr/bin/env bash
# 为互斥写设计生成两份可仿真网表：跳过 memory_share 与经过 memory_share
# 再为冲突写设计生成一份经过 memory_share 的网表，用于优先级核对
set -euo pipefail

yosys -p "
read_verilog mem_excl.v
hierarchy -top mem_excl
proc
opt
memory_collect
opt -full
flatten
rename mem_excl mem_excl_noshare
write_verilog -noattr netlist_excl_noshare.v
"

yosys -p "
read_verilog mem_excl.v
hierarchy -top mem_excl
proc
opt
memory_share
memory_collect
opt -full
flatten
rename mem_excl mem_excl_share
write_verilog -noattr netlist_excl_share.v
"

yosys -p "
read_verilog mem_conflict.v
hierarchy -top mem_conflict
proc
opt
memory_share
memory_collect
opt -full
flatten
rename mem_conflict mem_conflict_share
write_verilog -noattr netlist_conflict_share.v
"

echo "netlists generated:"
ls -1 netlist_*.v
