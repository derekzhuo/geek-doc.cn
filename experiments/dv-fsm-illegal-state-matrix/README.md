# FSM 非法状态测试矩阵

**对应教程**：https://geek-doc.cn/chip-design/verification/dv-fsm-illegal-state-matrix.html （教程上线后生效）

本实验用 Icarus Verilog 和 SystemVerilog testbench 对 3 位编码状态机的 5 个合法状态、3 个非法编码逐项检查。恢复、保持、报错三种规格共用同一组向量，Node 独立参考模型逐字段检查 CSV 和汇总，不依赖仿真器打印的 PASS。

## 运行

需要 `iverilog`、`vvp`、`node` 和 POSIX shell：

```bash
make run
```

脚本依次执行正常、注入缺省恢复故障、移除故障恢复三组仿真。预期原始 `vvp` 退出码为 `0/1/0`，故障只在恢复规格的 `100/101/111` 三行出现。恢复阶段的日志、CSV、汇总和独立检查结果必须与正常阶段逐字一致。

`BUG_NO_DEFAULT_RECOVERY` 只把恢复规格的非法态缺省转移改为保持，用来证明原向量能捕获该缺陷；它不是另一套测试向量。

## 文件

- `fsm_illegal_spec.sv`：三套规格共用的状态机。
- `tb_fsm_illegal_matrix.sv`：24 个场景、105 项检查，输出 CSV 与汇总。
- `check.mjs`：独立状态转移表、CSV 逐字段比对和故障范围检查。
- `run.sh`：正常、故障、恢复回归及 `cmp` 检查。
- `expected/`：已知正确与已知故障的完整基准文本。

`build/`、`results/` 和仿真产物由运行脚本生成，可随时删除。实验不使用 cocotb。
