# 二进制与格雷码双向转换 RTL

**对应教程**：https://geek-doc.cn/soc-qemu/components/binary-gray-code-converter-rtl.html

本目录提供参数为 `WIDTH` 的 `bin2gray`、`gray2bin` 组合逻辑，以及独立向量生成、Icarus Verilog 功能检查、Yosys 综合后 SAT 等价证明和错误注入实验。

## 复现

依赖：

- Icarus Verilog 13.0（支持 SystemVerilog 的 `$fatal` 与 `$value$plusargs`）
- Yosys 0.47
- Python 3（实测 3.15.2，只使用标准库；解码脚本使用 `int.bit_count()`）
- Bash、`sed`、`grep`

在本目录执行：

```bash
bash run.sh
```

脚本从自身所在目录开始运行，不依赖调用时的当前路径。成功时末尾输出 `ALL_CHECKS_PASSED`，退出码为 0；任何功能错误、证明未成功或阴性对照未被拒绝都会使脚本非零退出。成功结束后删除 `build/`，原始日志保留在 `results/`。

## 检查内容

| 项目 | 覆盖与预期 |
|---|---|
| 小位宽穷举 | `WIDTH=1..8` 的全部输入，共 510 个；每个向量检查二进制转格雷、格雷转二进制和往返还原 |
| 补充向量 | `WIDTH=16` 的 7 个边界/定向输入与 57 个固定种子随机输入，共 64 个 |
| 检查总数 | 1148 次单向结果检查、574 次往返检查，合计 1722 次 |
| 形式等价 | `WIDTH=1、2、4、8`，两个方向分别综合，再与独立的逐位参考实现做 SAT 证明；四个位宽均为 `no model found: SUCCESS!` |
| 错误注入 | 把 `gray2bin` 最高位改成反相，`WIDTH=4` 穷举必须报告 `G2B mismatch` 和 `FAIL`，仿真非零退出 |
| 非法参数 | `WIDTH=0` 时 `[WIDTH-1:0]` 不是本文约定的有效数据范围；在 Icarus 13 流程中，两个方向均在仿真开始时触发 `WIDTH must be at least 1` 并以非零状态退出 |

预期向量由 `scripts/gen_vectors.py` 独立生成。二进制转格雷逐位计算相邻位异或；格雷转二进制使用从最低位开始的前缀奇偶计算，不直接复用 RTL 的从高到低递推。`vectors/w*.memh` 是打包后的输入对，高 `WIDTH` 位为预期二进制值，低 `WIDTH` 位为预期格雷值；`results/vector-manifest.json` 记录数量和随机种子。

形式流程先对每个方向执行 `synth` 和 `check`，写出对应位宽的门级 Verilog，再在 `formal_miter` 中与参考实现比较。`mismatch` 由两个方向输出的异或归约相或得到，`sat -verify -prove mismatch 0` 对全部输入赋值求解；找不到使 `mismatch=1` 的模型才表示证明成功。具体命令由 `run.sh` 按行执行，Yosys 日志中的 `Running command` 会记录完整命令序列。

## WIDTH=1 与 WIDTH=2

`bin2gray` 的 `bin >> 1` 在 `WIDTH=1` 时高位补零，因此 `gray = bin ^ 0`，输出与输入相同。`gray2bin` 的最高位直接赋值；循环从 `WIDTH-2` 开始，在 `WIDTH=1` 时初值为 `-1`，不执行循环，在 `WIDTH=2` 时只执行一次。模块没有复位、时钟或寄存器。

## 结果边界

这些检查证明的是：在本目录 RTL、参考算法、所测位宽和综合后组合逻辑模型中，编码映射及其逆映射一致。它们不证明任意更大位宽已经被本轮 SAT 覆盖，也不提供布局布线后的时序、毛刺、功耗、亚稳态或跨时钟域平均无故障时间结论。格雷码指针用于异步 FIFO 时，仍需遵守指针采样、回卷和同步器的完整设计约束。

`results/run.log` 保存完整运行输出；`results/formal_w*.log` 保存形式证明；`results/negative-control.log` 保存故障变体被拒绝的实际输出；`results/summary.txt` 汇总覆盖范围。重新运行会更新这些日志。
