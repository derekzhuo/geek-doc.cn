# Verilator 有符号性 lint 矩阵实验

**对应教程**：https://geek-doc.cn/eda/flow-verilator-signedness-lint-matrix.html （上线后生效）

同一份参数化 RTL 在 8/9 位、有符号/无符号、显式 `$signed`/`$unsigned` 六组配置下，
统一用 `verilator --lint-only -Wall` 检查，再用边界向量仿真核对 lint 结论与运行时行为。

## 目录

- `rtl/signed_math.sv`：参数化加/比较模块（IS_SIGNED 切换符号解释）
- `rtl/lint_probes.sv`：截断、混合符号运算与比较探针
- `rtl/cast_probes.sv`：显式 `$signed` / `$unsigned` 探针
- `tb/tb_signed.sv`：四组边界向量（0、1、符号位、全 1）
- `cpp/tb_main.cpp`：C++ 时钟驱动（--no-timing 流程）
- `run1.log`：完整 lint 矩阵 + 四配置仿真实录

## 复现

```bash
make lint   # 12 份 lint 日志 + logs/warning-matrix.log 汇总
make run    # 四配置 Verilator 仿真
make all    # 两者一次跑完
make clean
```

环境：Verilator 5.054（Apple clang 21，--no-timing，C++ main 驱动时钟）。

## 关键结论（以本机日志为准）

1. `WIDTHTRUNC` 只看位宽不看符号，截断在四组配置中全部报警。
2. `WIDTHEXPAND` 文案区分 `SIGNED` 与 `UNSIGNED`，对应符号扩展与零扩展两种硬件语义。
3. 无符号与有符号操作数混在同一表达式时，5.054 的 `-Wall` 不报警，语义变化只能靠边界向量仿真暴露。
