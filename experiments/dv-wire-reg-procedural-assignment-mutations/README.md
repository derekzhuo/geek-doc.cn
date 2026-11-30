# Verilog wire/reg 赋值变异矩阵

**对应教程**：https://geek-doc.cn/chip-design/verification/dv-wire-reg-procedural-assignment-mutations.html（上线后生效）

本目录用七个独立顶层比较声明类型、赋值方式与综合结构。`continuous_wire`、`procedural_comb`、`procedural_ff` 是合法基准；`invalid_reg_continuous`、`invalid_wire_procedural` 隔离两类类型错误；`multi_wire`、`multi_reg` 分别观察线网多驱动和变量多过程驱动。

## 复现

安装 Icarus Verilog、Verilator 和 Yosys 后，在本目录执行：

```bash
make run
```

脚本逐项运行编译、lint、仿真和综合，核对实际退出码、关键诊断及 `$dff`/`$dlatch` 数量。带 `FAULT_REG_CONT` 的故障版给组合 `reg` 额外加入连续驱动，要求 Icarus 以 1 拒绝；随后移除该定义，使用同一 testbench 的 12 项检查恢复复跑，并与正常基准逐字比较。多驱动线网另有 4 项真值检查。任何实际结果偏离预期都会令脚本退出 1，最后的 `RUN_PASS` 不是固定成功标记。

`results/` 保存各工具原始日志。`build/` 仅存放临时仿真产物，脚本退出时自动删除。

## 本次实测环境

- Icarus Verilog / vvp 13.0 stable
- Verilator 5.054（2026-11-01）
- Yosys 0.47
- x86_64 Mac，macOS 26.5.2
- 日期：2026-12-01

本次 27 次工具调用均符合预期。Yosys 在 `proc; check; stat` 阶段对组合 `reg` 给出 `$mux=1, $not=1, $dff=0, $dlatch=0`，对时序 `reg` 给出 `$dff=1`。Verilator 当前 lint 接受连续赋值到 `reg`，却拒绝过程赋值到 `wire`；这些结论只对应本目录源码、语言模式和版本。
