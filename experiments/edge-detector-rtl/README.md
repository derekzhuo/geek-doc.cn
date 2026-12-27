# 边沿检测模块：上升沿/下降沿检测实验

配套文章：`soc-qemu/components/edge-detector-rtl.md`（旗舰轨 R042）。

## 目录

- `rtl/edge_detector.v`：参数化 `SYNC_STAGES`（默认 2）两级同步 + 一拍历史寄存，输出 `sync_level`、`rise_pulse`、`fall_pulse` 两个单拍脉冲；同步复位 `rst_n` 清零全部寄存器。
- `rtl/edge_detector_direct.v`：阴性对照，未同步直接把本拍输入与上一拍寄存器比较，暴露异步毛刺在时钟沿之间造成的组合误触发。
- `tb/tb_edge_detector.v`：10 ns 时钟，独立 4 位采样历史参考模型，逐拍比对同步电平与边沿脉冲；覆盖复位初值、复位期间输入为高、输入保持、1 ns/3 ns 毛刺阴性对照、每拍翻转与 0→1→0 / 1→0→1 连续边沿、高电平期间复位、200 拍伪随机对拍。
- `results/run1.log`：固定工具版本下的完整真实命令输出（`bash run.sh`）；`results/edge_detector.vcd`：关键波形；`results/key-waveforms.txt`：从 VCD 摘出的 300–450 ns 跳变；`scripts/key-waves.mjs`：摘取脚本。

## 复跑

```bash
bash run.sh
node scripts/key-waves.mjs
```

依赖：Icarus Verilog 13.0（`iverilog -g2005 -Wall`）、Verilator 5.054、Yosys 0.47、Node.js（仅用于摘取 VCD 文本）。

## 实测结果

- Icarus Verilog 13.0：`RESULT=PASS checks=278 fails=0`；`CASE3` 1 ns 与 3 ns 毛刺均让未同步直采 `direct_rise` 误触发 1 次，同步后 `rise_pulse` 为 0；`CASE4` 连续边沿 `rise`/`fall` 单拍且不重叠；`CASE2` 保持 8 拍只出 1 个脉冲。
- Verilator 5.054 `--lint-only -Wall -Wno-fatal --top-module edge_detector`：零告警。
- Yosys 0.47 `proc; opt; stat`：6 个通用单元（`$and` 2、`$not` 2、`$sdff` 2，承载 `sync_q` 2 位与 `prev_q` 1 位共 3 个触发器位）。
- VCD 关键时间：311–312 ns 与 321–324 ns 两次毛刺仅触发 `direct_rise`；340 ns 输入拉高、355 ns 出现 `rise_pulse`；350 ns 输入拉低、365 ns 出现 `fall_pulse`。

本机为 macOS + 开源仿真/综合工具，不模拟亚稳态与真实器件延迟，不代表硅后实测或时序/面积签核结论。
