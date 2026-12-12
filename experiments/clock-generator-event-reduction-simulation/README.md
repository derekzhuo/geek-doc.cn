# 同相同频多时钟的仿真事件消减实验

**对应教程**：https://geek-doc.cn/eda/flow-clock-generator-event-reduction-simulation.html（上线后生效）

同一个 testbench 里挂 8 个同相、同频的消费模块时，两种功能等价的时钟组织方式对照：

- **结构 A（重复生成，`top_dupe`）**：8 条独立时钟线，各自翻转后单独 `eval()`，每个模块内再复制一份完全相同的分频使能逻辑；
- **结构 B（共享生成，`top_shared`）**：1 条时钟、1 份分频使能逻辑，扇出给全部 8 个模块。

两种结构跑同一组确定性 LFSR 激励，逐模块比对 checksum、采样次数与前 64 个采样事件，并附两组阴性对照（0 号时钟相位错开半拍、0 号分频使能初值错开一拍），验证对账机制确实能抓住采样关系被破坏的情形。

## 环境

- Verilator 5.020（Debian 包）、g++ 13.3，容器镜像 `geek-eda:ccache`（Ubuntu 24.04）；
- 宿主侧需要 Node.js（校验与汇总脚本）、Docker；
- 峰值 RSS 由 harness 读取 `/proc/self/status` 的 `VmHWM`，因此仿真进程需在 Linux 下运行。

## 运行

容器内一把跑完（无 node 时自动跳过校验/汇总，提示回宿主执行）：

```bash
docker run --rm -v "$PWD/../../..:/work" \
  -w /work/experiments/clock-generator-event-reduction-simulation \
  geek-eda:ccache bash run.sh
```

宿主侧两步入口（推荐，日志带完整命令回显；脚本会先在容器内执行 `make all`，并自动按仓库实际位置挂载）：

```bash
bash tools/docker-functional.sh   # 功能等价 + 阴性对照 + 复位后独立重跑 + node 对账
bash tools/docker-bench.sh        # 每模式 5 轮独立进程基准 + 中位数/区间汇总
```

原生 Linux 环境已安装 Verilator 5.x、g++ 与 Node.js 时，也可以不依赖 Docker：

```bash
make all
bash run.sh
```

可调变量：`HALF`（半周期数，默认 2,000,000）、`ROUNDS`（基准轮数，默认 5），均通过环境变量覆盖。

## 判据

`tools/validate.mjs` 共 6 条检查，任一不过即退出 1：

1. 两种结构的逐模块 checksum 与采样次数完全一致；
2. 前 64 个采样事件（时刻、模块、数据、checksum、序号）逐条一致；
3. 复位后独立重跑与首次结果逐字节一致（确定性）；
4. 相位错位阴性对照被 checksum 与边沿时刻抓到；
5. 使能相位阴性对照被 checksum 抓到（采样次数不变、采样数据改变）；
6. 故障只污染 0 号模块，其余 7 个模块结果不变。

## 结果文件（`results/`）

- `func_*.checksum.tsv` / `func_*.edge.tsv`：四种功能运行的逐模块对账与采样事件；
- `bench.tsv`：5 轮 × 2 模式的 eval 次数、时钟翻转次数、墙钟毫秒、峰值 RSS；
- `summary.txt`：中位数与 min~max 区间、事件比与加速比；
- `bench_*.log`：每轮基准的原始 METRICS 输出。

参考量级（2026-12 实测，2,000,000 半周期、8 模块、5 轮中位数）：eval 次数 16,000,001 对 2,000,001（8.00x），墙钟 1267.6ms 对 108.8ms（约 11.6 倍），峰值 RSS 两者同为约 4 MB、无实质差异。

## 边界

结论只适用于同相、同频、采样关系固定的时钟。相位错位、不同频或异步时钟不属于本实验的等价前提，阴性对照正是用来演示前提被破坏时对账如何失败。

## 目录约定

`obj_dir/` 为构建产物，已在 `.gitignore` 忽略；`make clean` 只删除构建目录，不清理已归档 results。仓库只保留源码、脚本、README 与 results。
