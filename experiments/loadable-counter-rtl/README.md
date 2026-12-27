# 可加载计数器：同拍优先级与回绕边界实验

配套文章：`soc-qemu/components/loadable-counter-rtl.md`（旗舰轨 R040）。

## 目录

- `rtl/loadable_counter.v`：8 位可加载计数器，显式同拍优先级 `rst_n < load < en`，`tc` 在计数值为 `8'hFF` 时置 1。
- `tb/tb_loadable_counter.v`：独立参考模型，含 4 组定向场景（复位优先、load 优先与连续 load、回绕、保持）与 500 拍随机激励，逐拍比对 `cnt` 与 `tc`。
- `results/iverilog.log`、`results/verilator.log`、`results/yosys-stat.log`：实测日志。

## 复跑

```bash
iverilog -g2005 -o results/sim.vvp rtl/loadable_counter.v tb/tb_loadable_counter.v
vvp results/sim.vvp | tee results/iverilog.log
verilator --lint-only -Wall -Wno-fatal --top-module loadable_counter rtl/loadable_counter.v 2>&1 | tee results/verilator.log
yosys -p 'read_verilog rtl/loadable_counter.v; hierarchy -check -top loadable_counter; proc; opt; stat'
```

## 实测结果

- Icarus Verilog 13.0：`RESULT=PASS checks=511`；定向输出 `CASE1 reset priority: cnt=00 tc=0`、`CASE2 load priority + tc: cnt=ff tc=1`、`CASE3 wraparound: cnt=01 tc=0`、`CASE4 hold: cnt=01 tc=0`。
- Verilator 5.054 `-Wall -Wno-fatal`：零告警。
- Yosys 0.47：`6` 个单元（`$add` 1、`$eq` 1、`$mux` 2、`$reduce_bool` 1、`$sdffe` 1）。

本机为 macOS + Icarus Verilog / Verilator / Yosys 仿真，不代表硅后实测或频率/面积签核结论。
