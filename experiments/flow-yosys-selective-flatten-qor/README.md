# Yosys 选择性 flatten：三档层次与统计对照

**对应教程**：https://geek-doc.cn/eda/flow-yosys-selective-flatten-qor.html （文章发布后可访问）

这个实验用同一个三层 Verilog 设计，比较保留层次、只展开 `qor_core/u_arith`、全量展开三种流程。三档在展平后统一执行 `hierarchy` 清理、`opt`、`wreduce`、`peepopt`、`alumacc`、`techmap`、基础 `abc`、`opt_clean`、`check` 和 `stat`。

## 复现

环境：Yosys 0.33、Python 3.12.3、Bash。默认使用本机已有的 `geek-eda:0.4-flow` 容器镜像。

```bash
make run
```

已有 Yosys 0.33 和 Python 3 的环境也可以直接运行：

```bash
YOSYS=yosys bash run.sh
```

脚本依次执行 `scripts/preflight.ys` 与三种流程，完整输出写入 `results/run1.log`，各流程日志写入 `logs/`。分析脚本读取 `results/*.json` 和各流程日志，生成：

- `results/summary.csv`：模块数、递归叶单元数、Yosys 层次汇总中的 wires/wire bits/cells。
- `results/modules.csv`：每个模块的局部单元、层次引用、线网和单元类型。
- `results/visibility.csv`：RTLIL JSON 中 `acc_q`、`scaled`、`arith_sum` 相关线网名。
- `results/cell_types.csv`：递归展开后的叶单元类型与数量。
- `results/stat_sections.csv`：日志中各 stat 小节的原始数值。

## 本次结果

| 流程 | 最终模块数 | wires | wire bits | cells | 触发器 | check |
|---|---:|---:|---:|---:|---:|---:|
| 保留层次 | 3 | 152 | 323 | 181 | 20 | 0 problems |
| 只展开 `qor_core/u_arith` | 2 | 160 | 331 | 180 | 20 | 0 problems |
| 全量展开 | 1 | 161 | 332 | 181 | 20 | 0 problems |

`cells` 是沿 `qor_top` 例化树递归展开后的叶单元数；保留层次时不会把 `qor_core` 和 `qor_arith` 实例引用重复算成内部硬件。`wires` 与 `wire bits` 沿用 Yosys 的跨模块 stat 汇总，包含各模块边界上的线网对象，不是物理互连线数量或长度。

局部展开后，目标寄存器在 `qor_core` 中的名字为 `u_arith.acc_q`；全量展开后，在 `qor_top` 中的名字为 `u_core.u_arith.acc_q`。参数化派生模块的完整名称可在 `results/modules.csv` 中查看。

## 结论边界

这些数字只描述本次 Yosys 0.33 命令流程下的网表规模、模块组织和名称可见性。实验没有使用真实 Liberty 面积/延迟模型、线负载模型或静态时序分析，因此不能据此声称面积、关键路径、时序、功耗或实际器件资源获得改善，也不能把一个单元的增减解释成普遍收益。
