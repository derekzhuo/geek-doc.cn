# SystemVerilog logic 单驱动规则实验

**对应教程**：https://geek-doc.cn/chip-design/verification/dv-logic-single-driver-rule.html（上线后生效）

本实验比较 `logic` 变量的单连续赋值、双连续赋值、连续赋值与 `always_comb` 过程赋值混用，并用 `wire logic` 对照四态线网的多驱动裁决。Icarus Verilog 与 Verilator 分别执行合法编译、故障诊断和恢复复跑。

Icarus 的正常与恢复仿真使用相同的九组四态向量；Verilator 使用四组两态向量，并显式设置 `--x-initial 0`。两组结果分开解释，不把 Verilator 的两态输出当作四态冲突行为。运行会输出 CSV、VCD、逐项原始日志与退出码。

## 运行

需要 `iverilog`、`vvp`、`verilator`、C++ 编译器与 Node.js。

```bash
make run
```

脚本把各次命令输出、退出码、CSV 和 VCD 保存在 `results/`。变量双连续与连续加过程两个故障编译预期非零；完整脚本只有在故障均被目标诊断捕获、合法与恢复仿真退出为零且独立校验通过时才返回零。仓库中的 `run1.log` 是一次完整成功运行的原始记录，包含命令跟踪与最终退出码。

```bash
make clean
```

该命令只删除 `build/` 编译中间物，保留 `results/` 和 `run1.log`。
