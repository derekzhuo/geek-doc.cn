# 回归 worker CPU 绑核对照实验

**对应教程**：https://geek-doc.cn/concepts/process/taskset-regression-worker-affinity.html（上线后生效）

并行仿真回归里，给每个 worker 用 `taskset` 绑核到底能不能降低耗时抖动？把多个 worker 重叠绑到同一组 CPU 上超售，又会在什么地方付出代价？本实验用一个确定性 CPU 密集 worker（固定数组运算 + FNV-1a 校验和，单任务约 0.5 秒）模拟单个回归仿真任务，对完全相同的 8 个 worker 跑四组对照、每组 7 轮：

- **free（自由调度）**：不设亲和性，CFS 在容器 12 个核上自行放置；
- **pinned（独立绑核）**：8 个 worker 分别钉在 CPU 0..7，互不重叠；
- **overlap（2:1 超售）**：8 个 worker 全部只允许跑在 CPU 0..3；
- **extreme（4:1 极端超售）**：同样 8 个 worker 全部挤在 CPU 0..1。

每个 worker 输出一行 TSV：任务时长（进程内 `CLOCK_MONOTONIC` 微秒计时）、校验和、自愿/非自愿上下文切换增量（`/proc/self/status` 首尾差值）、CPU 迁移次数（运行中按轮采样 `sched_getcpu()` 统计变化）。`bin/stats` 对 56 个样本算最近秩法真实分位数（min/p50/p95/max）与标准差，并核对全部 worker 校验和一致。

## 环境

- Docker 镜像 `geek-eda:ccache`（Ubuntu 24.04，容器 12 核，内核 6.5.11-linuxkit）；
- g++ 13.3.0，`taskset` 来自 util-linux；容器内无 perf/pidstat/mpstat，调度统计全部来自 `/proc` 与 `sched_getcpu()`。

## 运行

```bash
docker run --rm -v "$PWD/../..:/work" \
  -w /work/experiments/taskset-regression-worker-affinity \
  geek-eda:ccache bash run.sh
```

可用环境变量调整：`W=8 ROUNDS=7 ITER=200000 bash run.sh`。一屏总览：`bash tools/overview.sh`（只摘录 `results/` 既有日志，不重跑）。

## 目录

- `cpp/worker.cpp`：确定性 CPU 密集 worker；`cpp/stats.cpp`：分位数与调度统计汇总器；
- `tools/`：`free.sh` / `pinned.sh` / `overlap.sh` / `extreme.sh` 四个分组脚本与公共驱动 `common.sh`、总览 `overview.sh`；
- `results/<mode>/`：每轮 worker TSV、整组墙钟 TSV 与汇总 `summary.txt`；`results/*.log` 为带命令回显的完整日志；
- `bin/` 为编译产物，不入库。

## 关键结论（本次实测）

- 不超售时自由调度已经很好：墙钟中位数 566ms，单任务标准差 11.0ms；独立绑核墙钟 591ms 并未更快，但标准差降到 4.6ms，抖动收窄约 58%；
- 超售的代价集中在非自愿上下文切换：每 worker 均值从自由组 5.4 次升到 2:1 组 35.2 次、4:1 组 69.8 次，墙钟中位数分别退到 969ms（1.71 倍）与 1781ms（3.15 倍）；
- 短任务窗口内自由组没有观测到 CPU 迁移，反而是超售组在共享 mask 内出现迁移（56 个样本中 34 个至少迁移 1 次）；绑核消除迁移但不隔离宿主级噪声，pinned 组出现过单 worker 117 次非自愿切换的离群点。
