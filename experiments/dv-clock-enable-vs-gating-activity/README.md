# 时钟使能与门控的逐节点翻转实验

**对应教程**：https://geek-doc.cn/chip-design/verification/dv-clock-enable-vs-gating-activity.html

本目录比较同一 32 拍时钟、数据和使能序列下，时钟使能（CE）与低电平锁存门控两种 RTL 结构的逻辑活动。每个被监视标量每发生一次逻辑值变化，计数加一；这里不使用功耗模型，也不把计数换算为实片功耗。

## 运行

需要 Verilator 5.020 或兼容版本。未安装本地 Verilator 时，脚本使用 `geek-eda:0.2` 容器。

```bash
make run
```

运行分为四段：CE、正确门控、直接 AND 的错误门控、恢复正确门控。错误门控在三个高电平使能变化点产生额外采样，原始仿真退出 1；恢复段重用正确门控程序和完全相同的激励，CSV 必须与正确门控逐项一致。

`validate_results.py` 独立计算期望活动并检查四段退出码、14 个节点的 CSV 行、故障签名和恢复数据。任何空 CSV、缺失节点、额外失败或错误退出码都会使组合入口失败。

结果位于 `results/`：

- `ce.csv`、`gated.csv`：用于正文比较的正常结果；
- `fault.csv`、`fault.log`：错误门控的计数与行为反例；
- `recovery.csv`、`recovery.log`：同激励恢复结果；
- `*.compile.log`：三版编译记录。

## 生成数据图

```bash
python3 -m venv .venv
.venv/bin/pip install matplotlib
.venv/bin/python plot_activity.py results activity.svg
```

出图脚本只读取真实 CSV，不内置结果数值。被统计节点为 `clk`、`gclk`、`d0..d3`、`q0..q3` 和 `inv0..inv3`。`inv` 是 `q` 的组合反相，用于说明门控时钟停止不等于所有数据或内部节点停止变化。
