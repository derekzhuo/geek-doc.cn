# axi-data-width-converter

AXI4 数据宽度转换器（narrow↔wide）的 RTL 教学实验：一个共享的字节流重排 FIFO
（`byte_width_fifo`）加上一个串行化事务状态机（`axi_width_converter`），支持
`M=4B → S=16B`（upsizer）与 `M=16B → S=4B`（downsizer）两种配置，
逐拍保持 `WSTRB` 字节掩码语义，并正确处理未对齐起始地址、稀疏 strobe 与 4 KiB 边界。

## 目录

| 路径 | 说明 |
|---|---|
| `rtl/byte_width_fifo.v` | 字节流重排 FIFO：push 侧每个字节带地址与 valid 位（WSTRB=0 的字节也占位，保证空窗口照样出拍），pop 侧按对齐窗口 + 4 KiB 页上限组装并再生 strobe/last |
| `rtl/axi_width_converter.v` | AXI4 宽度转换器顶层：地址跨度换算为 slave 拍数、读写共用 FIFO、B/R 通道串行化 |
| `tb/tb_axi_width_converter.v` | 自检测试平台：随机反压 LFSR、稀疏 strobe、未对齐地址、监控写 `results/slave_out.txt` |
| `ref_model.py` | 独立 Python 字节级参考模型：`gen` 生成向量与预期，`check` 按通道逐字段对拍 |
| `run.sh` | 一键复现：两配置 `gen → iverilog/vvp → check → verilator lint → yosys check/stat` |
| `results/run1.log` | 一次完整运行的汇总日志（含实测输出） |
| `results/check_{up,down}.log` | 两种模式的对拍结果 |
| `results/expected_{up,down}.json` | 参考模型期望事件（逐通道） |
| `results/slave_out.txt` | 最近一次仿真的 slave 侧监控输出 |
| `results/tool-versions.log` | 本机工具版本（iverilog 13.0 / Verilator 5.054 / Yosys 0.47） |

## 复现

```bash
bash run.sh
```

依赖：`iverilog`、`vvp`、`python3`、`verilator`、`yosys`。

## 实测结果（2026-12-30）

```
===== MODE=up M_BYTES=4 S_BYTES=16 =====
TB_DONE transactions=11 sim_cycles=263
per-channel: SAW=6/6 SW=16/16 SB=6/6 SAR=5/5 SR=10/10 MR=36/36
RESULT=PASS (79/79)

===== MODE=down M_BYTES=16 S_BYTES=4 =====
TB_DONE transactions=11 sim_cycles=474
per-channel: SAW=6/6 SW=201/201 SB=6/6 SAR=5/5 SR=121/121 MR=32/32
RESULT=PASS (371/371)
```

`run.sh` 同时跑 `verilator --lint-only`（两种配置各 0 error，3 行报告）与
`yosys ... check -assert; stat`（断言错误 0；两个 FIFO 实例 3722 / 8018 单元，顶层 76 单元，design hierarchy 合计 11814 单元）。
