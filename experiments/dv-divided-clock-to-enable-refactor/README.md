# 分频时钟改时钟使能的事务等价实验

**对应教程**：https://geek-doc.cn/chip-design/verification/dv-divided-clock-to-enable-refactor.html

本目录用同一组复位和 24 拍源时钟激励比较两种脉冲发生器：分频时钟版在 `div_clk` 上升沿翻转输出，单时钟 CE 版在源时钟上升沿按相位条件翻转输出。检查点固定为每个有效源时钟沿后 1 ps，比较输出电平、相邻观察点事件和累计事务序号。

## 环境与运行

需要 Icarus Verilog 13.0 或兼容版本，以及支持 `Array.prototype.at` 的 Node.js。进入本目录执行：

```bash
make run
```

脚本重新生成独立期望，编译正常版与错误 CE 相位版，并依次运行正常、故障、恢复三段。预期原始 `vvp` 退出码依次为 0、1、0；故障版只把 `CE_PHASE` 从 1 改为 0，应产生 12 处失配。恢复段重用正常可执行文件，其 CSV 必须与正常版逐字节一致。

`reference.mjs` 只按规格生成期望，不读取 DUT 内部状态。`validate_results.mjs` 独立检查 24 行、13 字段、正常与故障输出、目标故障签名和恢复数据；任何不符合都会使 `make run` 失败。

## 结果文件

运行后保留 `results/`，包括：

- `expected.csv`、`expected.mem`：独立参考模型输出；
- `normal.csv`、`fault.csv`、`recovery.csv`：三段完整的逐拍观察结果；
- `*.actual.csv`：从实际结果拆出的五字段事务序列，供差异比较；
- `*.sim.log`、`*.exit`、`*.compile.log`：原始仿真记录、退出码与编译记录；
- `normal.vcd`、`fault.vcd`、`recovery.vcd`：对应三段仿真的波形。

`make clean` 只删除可重建的 `build/` 与 `results/`。本实验是固定复位起点下的 24 拍定向验证，不构成任意序列的形式等价证明。
