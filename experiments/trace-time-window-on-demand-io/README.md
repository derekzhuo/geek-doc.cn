# 仿真波形时间窗裁剪实验（trace-time-window-on-demand-io）

**对应教程**：https://geek-doc.cn/eda/flow-trace-time-window-on-demand-io.html （上线后生效）

同一个可注入故障的 16 位计数器设计，在 Icarus Verilog 下用五种 VCD 记录策略各跑一次，
回答一个工程问题：已知失败大概发生在什么时间，只在故障附近开波形，能省多少磁盘 IO，
又在什么条件下会把真正的故障点关在窗口外面。

## 目录结构

```text
rtl/counter_dut.v   带 inject_fault 注入端的计数器（故障拍 count 多走 1、置起 err_flag）
tb/tb_window.v      参数化测试台，plusarg 选择 dump 策略与窗口
run.sh              编译一次、跑五种策略、产出 matrix.tsv
verify.sh           隔离副本里重跑并做 38 项确定性断言
matrix.tsv          一次真实运行的快照数据
```

## 五种策略

| 模式 | plusarg | 记录区间（cycle） | 是否覆盖故障拍 2000 |
|---|---|---|---|
| full | `+MODE=full` | 0–3000 全程 | 是 |
| fixed | `+MODE=fixed` | 1800–2200 固定窗口 | 是 |
| trigger-on | `+MODE=trigger-on +TRIG=1900` | 1900–2100 触发后窗口 | 是 |
| trigger-early | `+MODE=trigger-early +TRIG=1000` | 1000–1200 过早触发 | 否 |
| trigger-late | `+MODE=trigger-late +TRIG=2100` | 2100–2300 过晚触发 | 否 |

测试台用 `$dumpon/$dumpoff` 控制记录区间；故障在第 2000 拍注入，
VCD 时间戳单位为 1ps（`timescale 1ns/1ps`），故障时刻对应 `#20000000`。

## 运行方式

```bash
make run      # 生成 matrix.tsv
make verify   # 隔离临时副本里重跑并校验，末尾应输出 checks pass=38 fail=0 / VERIFY ALL-OK
```

需要本机具备 iverilog 12 与 vvp；参考环境为 Ubuntu 24.04 容器（Linux x86_64）。

## 断言覆盖什么

`verify.sh` 共 38 项，全部针对确定性事实，不依赖耗时数字：

- 五种策略各产出非空 VCD，仿真都检测到同一次注入故障；
- full/fixed/trigger-on 的 VCD 包含故障时间戳，early/late 确定不包含；
- 四个窗口 VCD 都严格小于全程 VCD，且首个时间标记与窗口起点严格对应；
- 五个 VCD 哈希互不相同；两次 full 运行剔除 `$date` 头后逐字节一致（证明波形内容可复现，
  差异只来自头里的墙钟时间）。

`elapsed_ms` 只做正数检查，不作为跨机器比较依据。
