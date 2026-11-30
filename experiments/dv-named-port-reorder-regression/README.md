# 命名端口连接回归

**对应教程**：https://geek-doc.cn/chip-design/verification/dv-named-port-reorder-regression.html

这个最小实验比较位置连接和命名连接在端口交换、新增输入、端口缺接及参数默认值变化时的行为。`scale_gate` 的接口契约固定为：`result_valid=valid`，只有 `valid && enable` 时输出 `data*GAIN`，正常 `GAIN=2`。

## 环境与运行

- Icarus Verilog 13.0 stable
- Verilator 5.054（2026-11-01）
- Node.js v26.3.0
- 2026-12-01

```bash
make run
```

入口对每个用例分别运行 Verilator lint、Icarus 编译、vvp 仿真和独立 Node.js 检查。故障用例的检查器退出 1 是预期结果；只有故障签名符合预期、恢复用例退出 0 且恢复轨迹与基线相同，整个入口才成功。

## 实测矩阵

| 用例 | 变更 | Verilator lint | Icarus 编译 | 独立功能检查 |
|---|---|---:|---:|---:|
| `baseline_named` / `baseline_positional` | 原始接口 | 0 | 0 | 8 向量、16 字段全过 |
| `swap_named` | 仅交换 DUT 的 `enable/valid` 声明 | 0 | 0 | 全过 |
| `swap_positional` | 仅交换 DUT 的 `enable/valid` 声明 | 0 | 0 | 退出 1，4 个精确差异 |
| `missing_named` | 删除 `.valid(valid)` | 1，`PINMISSING` | 0，悬空告警 | 退出 1，13 个字段差异 |
| `missing_positional` | 第二个位置留空 | 1，`PINNOCONNECT` | 0，悬空告警 | 退出 1，13 个字段差异 |
| `add_named_legacy` / `add_positional_legacy` | 尾部新增并参与逻辑的 `ready`，旧实例不改 | 1，`PINMISSING` | 0，悬空告警 | 各退出 1，8 个字段差异 |
| `add_named_fixed` / `add_positional_fixed` | 显式连接 `ready=1` | 0 | 0 | 全过 |
| `param_named` / `param_positional` | 仅把默认 `GAIN` 从 2 改为 3 | 0 | 0 | 各退出 1，3 个精确数据差异 |

本次共 8 个正常用例和 7 个预期功能失败用例。Icarus 13.0 对尾部少给一个有序端口以及命名端口缺接都给出悬空告警但仍编译成功，因此不能把这些结论写成其他版本必然报错。

## 变异与恢复

至少重放两类针对核心语义的变更：

1. 只交换 DUT 声明中的 `enable/valid`。位置连接的 `result_valid` 在向量 1、2、5、6 出错；恢复声明顺序后，8 条 `OBS` 与位置连接基线逐项一致。
2. 只删除命名实例的 `.valid(valid)`。lint 报 `PINMISSING`，功能检查以 1 退出；补回映射后，8 条 `OBS` 与命名连接基线逐项一致。

参数用例没有同时交换端口，端口交换用例也没有修改 `GAIN`，避免把多个变更混在一起归因。

## 独立检查与无效证据拒绝

`tb/tb_scale_gate.sv` 只施加 8 个固定向量并输出 `OBS`，不计算通过数。`verify.mjs` 从接口契约重新计算每个 `result_valid` 和 `result`，要求每个向量恰好出现一次，并核对交换和参数故障的精确签名。

同次运行还确认以下输入均被非零退出拒绝：

- 空日志；
- 只有运行头和自报通过数、没有观察记录；
- 在完整正确日志后追加错误的 `SELF_REPORT pass=999`；
- 用不匹配的 `RUN_ID` 复用旧日志；
- 删除第 7 号向量，使记录数不足。

`results/run1.log` 保存完整命令、诊断和退出码；`results/*_sim.log` 保存各用例原始观察，`results/negative/` 保存无效证据样本。
