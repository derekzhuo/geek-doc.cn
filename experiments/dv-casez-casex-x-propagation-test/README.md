# case / casez / casex 四态选择实验

**对应教程**：https://geek-doc.cn/chip-design/verification/dv-casez-casex-x-propagation-test.html

本实验用一位选择信号的 0、1、X、Z 四个取值，对照 `case`、`casez`、`casex` 的分支选择，并分别构造“Z 项最后”和“Z 项最前”两组探针。期望值保存在独立的 `expected.csv`，不是从被测结果生成。

## 运行环境

- macOS，Icarus Verilog 13.0（stable），`iverilog -g2012`
- 实验日期：2026-12-01
- 依赖：`bash`、`make`、`iverilog`、`vvp`

## 复现

```bash
make run
```

脚本依次执行：

1. 对四个选择值运行五种分支探针，共 20 项四态精确比较，并验证表头及 0、1、X、Z 各出现且仅出现一次；
2. 用重复选择值和错误表头执行异常表回归，要求均被指定诊断拒绝；
3. 用 `INJECT_UNINITIALIZED` 保留未初始化选择信号，要求仿真以非零状态退出，并核对指定失败原因；
4. 去掉故障宏、把选择信号初始化为 0，重新执行同一有效性检查和分支检查。

`run.sh` 使用 `set -euo pipefail`。正常命令经 `tee` 保存原始输出时，管道任一环节失败都会使脚本失败；预期失败的负向测试单独保存退出码，同时检查非零状态和失败标记，避免把无关崩溃当成预期结果。

## 文件

- `case_selectors.sv`：五种分支探针；
- `expected.csv`：人工依据四态匹配规则编写的独立期望表；
- `tb_case_matrix.sv`：读取期望表并用 `!==` 比较；
- `tb_uninitialized.sv`：未初始化故障及恢复后的共用检查；
- `run.sh`、`Makefile`、`test-invalid-tables.sh`：可复现入口与异常表回归；
- `logs/`：编译、矩阵、负向对照和恢复的原始记录。

分支编号 0、1、2、3 分别对应分支项 0、1、X、Z，15 表示 `default`。在 Z 项最前的探针中，`casez` 和 `casex` 对四种输入都先命中 Z 项，说明通配分支项也能吞掉 X 选择值。选择值 X 本身在 `casez` 中不作为通配符，则由 Z 项最后的那组探针单独验证：X 只会命中显式 X 项。

## 适用边界

这些结果是符合 IEEE Verilog/SystemVerilog 四态匹配规则的仿真行为，不代表 X 或 Z 是可直接综合的硬件数据通配符。可综合 RTL 不应依赖未初始化寄存器或显式 X/Z 分支；断言、覆盖率与协议检查仍需另行设计。
