# SystemVerilog 数组综合支持矩阵实验

**对应教程**：https://geek-doc.cn/chip-design/verification/dv-array-synthesis-support-matrix.html

本实验用同一组四个地址、四组写入数据，对固定 unpacked 数组、packed 数组和动态数组分别执行编译、功能仿真与综合尝试。结果只代表本目录记录的工具版本、源码和命令，不作为其他版本或所有 SystemVerilog 构造的通用结论。

## 实测环境

- Icarus Verilog 13.0 stable
- Verilator 5.054（2026-11-01）
- Yosys 0.47（git sha1 647d61dd9212365a3cd44db219660b8f90b95cbd）
- Node.js，用于独立检查日志和 JSON 网表统计

## 结果摘要

| 数组 | Icarus 编译与仿真 | Verilator 编译与仿真 | Yosys 0.47 综合 |
|---|---|---|---|
| 固定 unpacked `logic [7:0] mem [0:3]` | 4/4 通过 | 4/4 通过 | 通过；通用阶段 1 个 `$mem_v2`，映射后 64 个单元 |
| packed `logic [3:0][7:0] mem` | 4/4 通过 | 4/4 通过 | 通过；通用阶段 1 个 `$dffe`，映射后 239 个单元 |
| 动态 `logic [7:0] mem []` | 4/4 通过 | 4/4 通过 | 在声明处解析失败，保留原始错误 |

这里的单元数来自 Yosys 通用单元流程，不是 FPGA 资源占用或 ASIC 工艺面积。动态数组模型采用运行时 `new[4]` 分配，验证的是仿真语义；仿真通过不构成综合支持证据。

## 复现

```bash
bash -x ./run.sh
```

也可以执行 `make`。脚本会重建 `build/` 和 `results/`，逐条保存版本、编译、仿真与综合命令及原始退出码，随后执行结果检查和篡改负向测试。

- `results/matrix.tsv`：由检查结果和网表 JSON 生成的版本化矩阵。
- `results/tool.log`：供检查器读取的汇总记录。
- `results/tools/*.log`：每次工具调用的原始记录，包括命令与退出码。
- `results/run1.log`：一次完整运行的终端记录。
- `build/*_generic.json`、`build/*_mapped.json`：可综合用例在两个阶段写出的网表。

正常路径共有 28 个读回检查：三种数组各经 Icarus 与 Verilator 执行四次，再加故障修复后的四次恢复检查。故障版本把固定 unpacked 数组读数据异或 `8'h01`，四项检查全部失败，原始 `vvp` 退出码为 1；移除故障宏后，原四项激励全部恢复通过，退出码为 0。

检查器不接受只有摘要的日志。它逐项核对期望值、实际值、状态与通过数，并要求动态数组的 Yosys 非零退出和原始诊断同时存在。七类负向测试分别覆盖空日志、删除逐项记录、篡改通过数、把综合失败改为成功、删除动态数组诊断、把故障状态改为通过以及删除恢复记录。

使用 `make check` 可只复查已有记录；`make clean` 删除可重建的构建物和结果。
