# 同步复位扇出事件峰值画像实验

**对应教程**：https://geek-doc.cn/concepts/perf/reset-fanout-event-storm-profile.html（上线后生效）

同一个 16,384 个 32 位寄存器的 Verilator 周期模型，在相同稳态向量下比较三种复位长度：

- **长复位（long）**：复位保持 1,024 个时钟周期，复位期间每拍重写全部 16,384 个寄存器；
- **短复位（short）**：复位保持 64 个时钟周期；
- **仅初始化（init）**：复位只保持 1 个时钟周期，随后进入同一组 10,000 个稳态周期。

稳态阶段每拍只更新每 32 个寄存器中的第一个，即 512 个寄存器；三组的稳态周期数、最终 checksum 和累计更新次数必须完全一致。实验按 256 个周期分箱记录墙钟时间，用来区分复位阶段的集中写入和稳态阶段的稀疏计算热点。

## 环境

- Verilator 5.020、g++ 13.3，容器镜像 `geek-eda:ccache`（Ubuntu 24.04）；
- 宿主侧需要 Node.js、Docker；
- 峰值 RSS 通过 `getrusage(RUSAGE_SELF)` 读取，Linux 下单位为 KB。

## 运行

容器内一把跑完（容器无 Node 时会跳过宿主对账与汇总，提示回宿主执行）：

```bash
docker run --rm -v "$PWD/../../..:/work" \
  -w /work/experiments/reset-fanout-event-storm-profile \
  geek-eda:ccache bash run.sh
```

宿主侧两步入口：

```bash
bash tools/docker-functional.sh   # 构建 + 三组功能运行 + Node 对账
bash tools/docker-bench.sh        # 每组 5 个独立进程基准 + 中位数/区间汇总
```

原生 Linux 已安装 Verilator 5.x、g++ 与 Node.js 时，也可以直接执行：

```bash
make all
bash run.sh
```

可调变量：`LONG_RESET`（默认 1024）、`SHORT_RESET`（默认 64）、`INIT_RESET`（默认 1）、`STEADY_CYCLES`（默认 10000）、`ROUNDS`（默认 5）。

## 判据

`tools/validate.mjs` 共 13 条检查：

1. 三组稳态周期数一致；
2. 三组最终 checksum 一致；
3. 三组累计稳态更新次数一致；
4. 三种复位长度分别等于 1024、64、1；
5. 每组都有复位与稳态分箱画像；
6. 长复位的单周期成本高于稳态单周期成本。

## 结果文件

- `func_*.summary.tsv`：三组功能运行的总览指标；
- `func_*.phase.tsv`：每 256 周期一个分箱的阶段画像；
- `bench.tsv`：5 轮 × 3 模式的原始规整数据；
- `bench_*.log`：每轮基准的原始终端输出；
- `summary.txt`：中位数、min~max 区间、复位阶段占比和单周期成本比。

参考量级（2026-12 实测，16,384 寄存器、10,000 稳态周期、5 轮中位数）：长复位组复位阶段 27.030 ms，占总墙钟 19.2%；复位路径 26.396 μs/周期，稳态路径 11.377 μs/周期，长复位单周期成本约 2.32 倍。单周期 init 数值只含一个样本，计时抖动大，不用于性能结论。

## 边界

这个实验测量的是 Verilator 周期模型里的 C++ `eval()` 墙钟成本，不是事件驱动仿真器的离散事件队列，也不是硅片功耗或复位树延迟。物理复位树、recovery/removal 和复位偏斜问题需要单独的综合与时序签核证据。

## 目录约定

`obj_dir/` 是构建产物，已在 `.gitignore` 忽略；`make clean` 只删除构建目录，不清理归档结果。仓库只保留源码、脚本、README 与 results。
