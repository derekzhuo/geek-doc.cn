# flow-yosys-memory-share-exclusive-write

**对应教程**：https://geek-doc.cn/eda/flow-yosys-memory-share-exclusive-write.html

用 Yosys 0.33 的 `memory_share` pass 研究同一块 RAM 的两个写口在什么条件下能合并成一个写口，以及合并后写优先级由谁决定。两只设计都用组合读 `assign q = mem[addr]`，把变量隔离在写路径上。

## 设计文件

| 文件 | 写口关系 |
|---|---|
| `mem_excl.v` | 两个 always 块分别在 `we && !sel` 与 `we && sel` 时写同一 `mem[0:3]`，使能条件互斥 |
| `mem_conflict.v` | 两个 always 块由独立的 `we_a`、`we_b` 控制，可以同周期有效，写条件不互斥 |

## 三个场景与实测结论

| 场景 | 命令 | 实测结论 |
|---|---|---|
| 互斥写，share 之前 | `run-flow.sh` 场景 1 | `$memwr_v2` 写口 2 个，模块 12 个单元格 |
| 互斥写，share 之后 | 场景 2 | 日志 `Merging ports 0, 1`，写口降为 1 个，多出 1 个 `$mux` 与 1 个 `$or` 承担数据选择与使能合并 |
| 冲突写，share 之后 | 场景 3 | 照样合并为 1 个写口，pass 不发任何警告 |

## 穷举仿真

`run-sim.sh` 先导出三份可仿真网表（互斥设计跳过/经过 share 的两份、冲突设计经过 share 的一份，经 `memory_collect` 降级后用 yosys 自带 simlib 配合 iverilog 12.0 仿真）：

- 互斥设计三向对照（RTL vs 无 share 网表 vs share 网表）：8192 个覆盖 sel/we/addr/数据全组合的周期加 8 个写后读回点，三路逐拍一致，`EXCL EXHAUSTIVE PASS`。
- 冲突设计双向对照：4096 周期含 1024 个两口同时写的双写周期，其中 512 个失配（占总周期八分之一）。share 合并出的硬件写口用 `_07_ = we_a ? d_a : d_b` 恒定给 A 口优先级、使能取 `we_a | we_b`；而 iverilog 对同一内存的双非阻塞写没有稳定赢家。
- 纯 RTL 胜负探针（`run-winner.sh`，`tb_winner.v`）：1024 个双写周期里 iverilog 让 A、B 各生效 512 次，固定同地址连续双写时生效方按 A、B、A、B 逐拍交替。硬件恒定选 A，故仅当仿真轮到 B 赢的 512 拍失配；定向用例 4/4 落 B 只是进入相位的巧合，并非 B 口有确定性特权。

结论：`memory_share` 合并只看地址与结构，不检查写条件是否真互斥；同周期双写在 Verilog 里本就属于进程顺序未定义的竞态，仿真器结果随调度历史漂移、综合器按端口 0 恒定优先，二者分歧无法靠调工具消除。要保证仿真与硬件一致，写使能必须在 RTL 层面做成互斥。

## 复现

需要 Docker 镜像 `geek-eda:0.4-flow`（Yosys 0.33 + Icarus Verilog 12.0）：

```bash
# 写口数量与合并日志对照
docker run --rm -v "$PWD":/work -w /work geek-eda:0.4-flow bash run-flow.sh
# 网表生成 + 三向穷举仿真 + 冲突优先级
docker run --rm -v "$PWD":/work -w /work geek-eda:0.4-flow bash run-sim.sh
# 只看合并后的仲裁 mux
docker run --rm -v "$PWD":/work -w /work geek-eda:0.4-flow bash run-arbitration.sh
# 纯 RTL 探针：双写胜负分布与连续双写相位
docker run --rm -v "$PWD":/work -w /work geek-eda:0.4-flow bash run-winner.sh
```
