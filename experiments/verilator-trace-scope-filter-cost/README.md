# Verilator 波形范围裁剪实测：全层次、接口层与关键状态的取舍

**对应教程**：<https://geek-doc.cn/eda/flow-verilator-trace-scope-filter-cost.html>

用一个两层结构的故障实验核（顶层 `fault_alu`：三态 FSM + 周期计数器 + 取数锁存；子模块 `alu_pipe`：三级流水寄存器 + 32 位累加器）和同一份带 C++ 黄金模型的测试平台，固定 50 万周期，只改变 Verilator 的波形裁剪方式，量化三件事：

- **层次粗裁（`--trace-depth 1`）**：只录顶层深度内的信号，子模块内部寄存器整块消失，VCD 信号数 32 → 19；
- **信号精修（`/* verilator tracing_off */`）**：按声明位置排除瞬态流水寄存器、保留累加器 `acc`，信号数 32 → 28；
- **诊断深度差异**：进位链在第 256–260 拍被钉零的预设故障，三档症状检出完全一致（首个分歧均在第 268 拍、签名相同），但根因信号 `carry_chain` 只在全层次波形里直接可见。

## 目录

- `rtl/fault_alu.sv`：两层结构 RTL，`INJECT_FAULT` 参数注入钉零故障，`TSTATE_RESTRICT` 宏控制 `tracing_off` 段
- `tb/tb_main.cpp`：测试平台，`--cycles` / `--vcd` 参数，内置与无故障数据通路逐拍等价的黄金模型，输出分歧数、首个分歧拍号与 64 位折叠签名
- `Makefile`：`sim-full` / `sim-iface` / `sim-state` 三个构建目标，各自独立 `obj/<cfg>` 目录
- `run.sh`：一键证据采集（环境信息 → 三档干净重建 → 每档五轮计时 → VCD 体积与信号统计 → 可见性矩阵 → 故障诊断汇总）
- `results/`：2026-12-05 在 Verilator 5.020 / g++ 13.3 / 12 核容器下的完整实测日志（含 `/usr/bin/time -v` 原始计时）

## 依赖

- Verilator 5.x（实测 5.020，需支持 `--trace-depth` 与 tracing pragma）
- g++（支持 C++17，实测 13.3）、GNU make、`/usr/bin/time`（GNU time，容器内 `apt-get install time`）
- 复现环境为 Docker 镜像 `geek-eda:ccache`（Ubuntu 24.04，12 核）；Linux 本机装好上述工具亦可

## 复现

```bash
docker run --rm -v "$PWD":/work -w /work geek-eda:ccache bash run.sh
```

单独构建并运行某一档：

```bash
make sim-full                                   # 或 sim-iface / sim-state
./sim-full --cycles 500000 --vcd waves/full.vcd
```

`obj/`、`waves/` 与各档可执行文件由 `.gitignore` 排除。

## 实测结论（results/，50 万周期、五轮中位）

| 配置 | 信号数 | 墙钟中位（秒） | User CPU（秒） | 峰值 RSS（KiB） | VCD 字节 | 相对体积 |
|---|---:|---:|---:|---:|---:|---:|
| full（全层次） | 32 | 0.69 | 0.22 | 4336 | 59,712,135 | 100% |
| iface（depth 1） | 19 | 0.63 | 0.24 | 4332 | 50,474,706 | 84.5% |
| state（tracing_off） | 28 | 0.62 | 0.24 | 4332 | 50,475,068 | 84.5% |

三档故障诊断输出逐字相同：`outputs=153950 mismatches=153868 first_mismatch_cycle=268 signature=0x489c703f4feb9dc1`。干净构建耗时 3.72–3.82 秒、构建期峰值驻留内存 258,700–260,012 KiB，三档无实质差异。

## 适用边界

- 两个裁剪旋钮都依赖真实层次或声明位置：单模块设计被 Verilator 打平后，`--trace-depth` 没有可切的边界，三档 VCD 会完全相同；
- VCD 体积由信号数与跳变率共同决定，本设计里 19 信号与 28 信号两档体积几乎相等，不能只按声明数估算文件量；
- 墙钟收益（约 10%）来自写盘路径，仿真计算本身极轻；大设计上收益占比会随 trace 写量变化，必须按自己设计的实测数据决策。
