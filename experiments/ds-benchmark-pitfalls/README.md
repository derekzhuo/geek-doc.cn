# ds-benchmark-pitfalls

**对应教程**：https://geek-doc.cn/data-structures/intermediate/ds-benchmark-pitfalls.html

同一组 C17 微基准的四种失真对照：结果未使用导致循环被优化、新映射内存首轮缺页、粗粒度时钟把短操作读成 0，以及共享 CPU 上的调度离群。每个场景同时保留错误口径与相对可信的口径，并保存逐轮原始 CSV。

## 环境

- Linux x86_64 容器（Docker Desktop，内核 6.5.11-linuxkit）
- Ubuntu 24.04，GCC 13.3.0，GNU Make 4.3
- 编译选项：`-std=c17 -O2 -Wall -Wextra -Werror -Wpedantic -pthread`
- CPU 报告：Intel Core i7-9750H @ 2.60 GHz，容器可见 12 个 CPU；`cpu.max=max 100000`，`cpuset.cpus.effective=0-11`
- 运行日期：2026-12-21

镜像未提供 clang，因此本实验只固定 GCC，不比较编译器版本。容器也没有暴露 CPU 调频接口和 PMU，不能把墙钟波动进一步拆成频率变化、缓存争用或调度。

## 运行

在本目录执行：

```bash
docker run --rm -v "$PWD:/work" -w /work geek-eda:ccache \
  bash scripts/run-all.sh 2>&1 | tee run1.log
```

程序会重新编译并写入 `results/raw/*.csv`。随后在装有 matplotlib 的 Python 环境中汇总和绘图：

```bash
python3 analyze.py results/raw --json results/summary.json \
  --plot ds-benchmark-pitfalls-overview.svg
```

只看 JSON 汇总不需要 matplotlib：

```bash
python3 analyze.py results/raw
```

## 本次实测摘要

所有数值均为 9–15 轮的中位数或逐轮记录，完整数据见 `results/raw/` 与 `results/run1.log`。

| 场景 | 错误/失真口径 | 对照口径 |
|---|---|---|
| 优化消除 | 结果未使用：100 万元素求和中位总耗时 39 ns，即 0.000039 ns/元素，函数符号被删除 | 返回值经内联汇编交给黑盒：886,760 ns，0.887 ns/元素；每轮校验和一致。`volatile` 逐次写为 960,045 ns，比黑盒高约 8.3% |
| 预热缺失 | 64,000,000 字节新映射首次遍历 6,387,698 ns（0.798 ns/元素），首轮记录 806 次 minor fault | 第 2–15 轮中位 4,209,611 ns（0.526 ns/元素），首轮/稳定态为 1.52 倍，后续 minor fault 为 0；稳定轮范围 3,737,552–5,044,378 ns |
| 时钟粒度 | `CLOCK_MONOTONIC_COARSE` 报告分辨率 1 ms；20,000 次单次短操作中 19,998 次耗时为 0，中位为 0，最大为 1 ms | 同一时钟下每批 1,000 / 20,000 / 200,000 次，中位为 0 / 150 / 105 ns/op；高精度时钟对应 96.29 / 99.73 / 102.38 ns/op，批量 200,000 时差异收窄到约 2.6% |
| 噪声邻居 | 400 万元素遍历的 neighbor 阶段最大 4.241 ns/元素，是 baseline 中位 0.826 的 5.13 倍 | baseline / neighbor / recovery 中位分别为 0.826 / 0.861 / 0.942 ns/元素；停止同 vCPU 算术邻居后中位数并未立即回落，因此不能把全部阶段差异归因于邻居 |

## 文件

- `bench.c`：四个实验及逐轮 CSV 输出
- `scripts/run-all.sh`：记录环境、编译、检查符号、运行全部实验
- `results/raw/`：逐轮/逐次原始数据
- `results/summary.json`：由 CSV 计算的汇总
- `results/run1.log`：完整运行日志
- `analyze.py`：汇总脚本与四面板图绘制

## 适用边界

这些绝对纳秒数只代表上述共享容器和这次运行，不是 CPU、语言或数据结构的固定性能。绑核只限制 Linux 调度 CPU，不等于独占物理核，也不能排除宿主机其他负载、SMT 共享和频率变化。
