# generate for 索引连接与错位故障实验

**对应教程**：https://geek-doc.cn/chip-design/verification/dv-generate-for-index-connection.html （上线后生效）

这个实验把单位脉冲送入由 `generate for` 生成的寄存器链，分别检查 N=1、N=2、N=5 的首级、中间级和末级逐拍轨迹。`MUTATE_OFF_BY_ONE` 会把非首级的输入索引从 `i` 改为 `i-1`，用于验证检查器能够识别功能错位，而不仅是确认代码可以展开和编译。

## 运行

需要 Icarus Verilog、Verilator、Node.js 和 `make`：

```bash
make run
```

脚本会重建 `build/` 和 `results/`，执行以下检查：

1. 正确版本分别以 N=1、2、5 编译和仿真；每个实例记录 N+5 拍。
2. 三个正确参数分别执行 Verilator lint。
3. 用空日志、只有自报通过计数的日志和被修改一拍的轨迹，确认独立检查器会拒绝无效证据。
4. 以 N=5 运行错位版本，要求原始仿真退出码非零，并核对完整故障签名。
5. 对错位版本执行 Verilator lint，展示合法索引仍可能连接错误。
6. 恢复正确索引后复跑同一 N=5 激励，要求轨迹与最初正确版本逐字节一致。

## 实测结果

环境为 x86_64 Mac、macOS 26.5.2、Icarus Verilog 13.0 stable、Verilator 5.054、Node.js v26.3.0，日期为 2026-12-01。

| 项目 | 结果 |
|---|---|
| 正确 N=1 | 6 条逐拍轨迹，0 个差异，仿真退出 0，lint 退出 0 |
| 正确 N=2 | 14 条逐拍轨迹，0 个差异，仿真退出 0，lint 退出 0 |
| 正确 N=5 | 50 条逐拍轨迹，0 个差异，仿真退出 0，lint 退出 0 |
| 错位 N=5 | 50 条轨迹中精确出现 8 个差异，首个为 cycle0/cell1，仿真退出 1 |
| 错位 N=5 lint | 退出 0，无连接功能告警 |
| 恢复 N=5 | 50 条轨迹全过，仿真退出 0，与正确 N=5 原始轨迹完全一致 |

## 文件

- `delay1.sv`：带同步复位的一拍寄存器。
- `pulse_chain.sv`：参数化生成链与错位变异开关。
- `tb_pulse_chain.sv`：单位脉冲激励和逐实例轨迹打印。
- `verify.mjs`：不采用自报计数、独立计算期望并验证完整轨迹的检查器。
- `run.sh`：编译、仿真、lint、负向检查与恢复复跑。
- `results/full-run.log`：一次完整运行的原始输出。
- `results/status.log`：编译、仿真和 lint 的原始退出码。
- `results/*_sim.log`、`results/*_lint.log`：各参数的独立原始记录。

`results/` 中保留原始结果；`build/` 是重新运行时可重建的编译目录。实验只覆盖二值单位脉冲、同步复位和寄存器链功能，不覆盖未知态、双向 neighbor 总线、物理时序或任意激励序列。
