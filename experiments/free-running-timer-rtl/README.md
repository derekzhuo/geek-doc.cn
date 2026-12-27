# 自由运行定时器：64 位计数、比较事件与低高字读取一致性实验

配套文章：`soc-qemu/components/free-running-timer-rtl.md`（旗舰轨 R041）。

## 目录

- `rtl/free_running_timer.v`：64 位自由运行计数器，复位最高、调试预置 `preset` 次之，正常运行时每拍加一；`match` 为与 `{cmp_hi, cmp_lo}` 的组合比较；`read_lo` 拉高一拍时把当前计数的高低 32 位同时锁存进 `snap_lo`/`snap_hi`，软件随后两次读 `cnt_lo`/`cnt_hi` 必得同一拍快照。
- `tb/tb_free_running_timer.v`：独立参考模型，含 4 组定向场景（复位、接近进位预置、比较命中、跨 32 位进位快照与非原子读取反例）与 500 拍随机激励，逐拍比对 `cnt`、`{cnt_hi, cnt_lo}` 快照与 `match`。
- `results/iverilog.log`、`results/verilator.log`、`results/yosys-stat.log`：实测日志。

## 复跑

```bash
iverilog -g2005 -o results/sim.vvp rtl/free_running_timer.v tb/tb_free_running_timer.v
vvp results/sim.vvp | tee results/iverilog.log
verilator --lint-only -Wall -Wno-fatal --top-module free_running_timer rtl/free_running_timer.v 2>&1 | tee results/verilator.log
yosys -p 'read_verilog rtl/free_running_timer.v; hierarchy -check -top free_running_timer; proc; opt; stat' 2>&1 | tee results/yosys-stat.log
```

## 实测结果

- Icarus Verilog 13.0：`RESULT=PASS checks=504`；`CASE4` 跨进位后 `cnt=0000000100000000`，快照 `{cnt_hi,cnt_lo}=00000000ffffffff`；若不做快照、先读低字后读高字，拼出的假值为 `00000001ffffffff`（既不是旧值也不是新值）。
- Verilator 5.054 `-Wall -Wno-fatal`：零告警。
- Yosys 0.47：`6` 个单元（`$add` 1、`$eq` 1、`$mux` 1、`$sdff` 1、`$sdffe` 2）。

本机为 macOS + Icarus Verilog / Verilator / Yosys 仿真，不代表硅后实测或频率/面积签核结论。
