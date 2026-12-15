# cgroup 回归内存隔离实验

**对应教程**：https://geek-doc.cn/concepts/container/cgroup-memory-max-regression-oom-containment.html

本实验用一个 24MiB 的正常测试和一个持续分配内存的失控测试，比较共享 cgroup 与逐测试独立 cgroup 的 OOM 结果。所有 cgroup 都由 Docker 容器创建，不使用嵌套 cgroup，也不修改宿主 cgroup。

## 环境

- Python 3
- Docker，支持 `--memory`、`--memory-swap` 和 `--cgroupns=private`
- 一个含 `g++` 的 Linux 镜像。原始结果使用本机 `geek-eda:ccache`（Ubuntu 24.04.5、g++ 13.3.0）；也可使用 `gcc:13`

## 复现

在本目录执行：

```bash
python3 scripts/run_scenarios.py \
  --results results/reproduced \
  --image gcc:13 \
  --rounds 3

python3 scripts/verify.py --results results/reproduced
```

`--results` 指向的目录必须不存在或为空。每轮结束后，脚本只删除本次创建的容器。`results/raw/` 保存本次原始结果，校验它时使用：

```bash
python3 scripts/verify.py --results results/raw
```

## 三组场景

| 场景 | normal | leak | cgroup 边界 |
|---|---:|---:|---|
| `shared96` | 24MiB 工作集，保持 2500ms | 每 25ms 分配并触碰 4MiB | 两个进程共享 96MiB 限额 |
| `shared192` | 相同 | 相同 | 两个进程共享 192MiB 限额 |
| `isolated48` | 相同 | 相同 | 两个容器各 48MiB，分别计量 |

每个容器的 `--memory-swap` 与 `--memory` 相同，因此不提供 swap。这里的 192MiB 是更宽松的共享组限，不是“完全无限制”对照组。

## 输出

- `runs.csv`：每轮进程退出码、耗时、最后分配位置、cgroup current/peak、OOM 事件增量和容器状态
- `summary.csv`：每个场景三轮的中位数
- `raw.json`：两个测试的 stdout/stderr，以及运行前后的完整 `memory.events`
- `manifest.json`：镜像、负载参数、二进制 SHA-256 和场景边界

共享场景中，`normal_*` 与 `leak_*` 的 cgroup 字段都来自同一个组。这些重复读数不表示两个进程都被 OOM 杀死，也不能用来识别具体被杀的进程；进程退出码、完成标记和 stdout 用于区分两个测试的结果。独立场景中的两组字段才分别属于 normal 和 leak。

`memory.events` 的 `oom_kill` 是 cgroup 级计数。`docker inspect` 的 `State.OOMKilled` 也不能单独证明容器主进程死亡：本实验的 sleep 主进程和容器在子进程被 kill 后仍保持运行。

## 本次结果

三轮结果如下，数值为中位数：

| 场景 | normal 退出/完成 | leak 退出 | leak 最后记录分配量 | leak 耗时 | normal 所属 cgroup 的 `oom_kill` 增量 |
|---|---|---:|---:|---:|---:|
| `shared96` | 0 / 3 轮完成 | 137 | 68MiB | 581.8ms | 1（与 leak 同组） |
| `shared192` | 0 / 3 轮完成 | 137 | 164MiB | 1237.5ms | 1（与 leak 同组） |
| `isolated48` | 0 / 3 轮完成 | 137 | 44MiB | 460.4ms | 0（独立 cgroup） |

三轮中 OOM killer 都选择了泄漏进程，但样本只有 9 轮，不能据此推断其他负载、内核或 oom_score 配置下也会作同样选择。
