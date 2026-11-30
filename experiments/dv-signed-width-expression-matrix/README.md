# SystemVerilog 符号位宽表达式矩阵

**对应教程**：https://geek-doc.cn/chip-design/verification/dv-signed-width-expression-matrix.html （教程上线后生效）

这个实验把 SystemVerilog 加法的三个决定因素分开：操作数位宽、操作数符号性和赋值上下文。4 位与 8 位、有符号与无符号、同宽与跨宽组合共产生 40 条观察记录、120 次独立结果比较。

## 运行

需要 Icarus Verilog、Python 3 和支持 Bash 的 shell，无需第三方 Python 包。

```bash
make run
```

`expression_matrix_tb.sv` 对同一表达式分别做原生位宽赋值、16 位上下文赋值和先自确定计算再拼接。`check_results.py` 不读取 RTL 生成的预期值，而是从日志里的原始输入重新执行扩展与加法，逐字段比较，并核对观察编号、组合数量和汇总数量。

运行还包含四类坏证据检查：空日志、只有汇总计数、错误观察数和缺少观察记录。随后用 `MUTANT_DROP_CASTS` 删除 `$signed` 与 `$unsigned` 转换，检查器必须返回非零；恢复正常源码后重新编译，结果必须与最初基线逐字一致。

## 文件

- `expression_matrix_tb.sv`：符号、位宽和上下文矩阵测试平台。
- `check_results.py`：独立二态整数预期模型与严格日志检查器。
- `self_test_checker.py`：空日志、自报计数、错误计数和缺行负检。
- `run.sh`：基线、负检、变异和恢复的完整运行入口。
- `results/`：真实仿真日志、检查结果和完整运行记录。

```bash
make clean
```

该命令只删除编译中间物，保留 `results/` 中的结果。
