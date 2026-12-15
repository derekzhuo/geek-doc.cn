# regression-worker-count-cpu-scaling

**对应教程**：https://geek-doc.cn/concepts/process/regression-worker-count-cpu-scaling.html （上线后生效）

这是一个确定性的回归测试代理，不是 RTL 仿真器。它用固定数量的独立进程测试研究 worker 池并发度、CPU 超售、整组完成时间、单测试延迟、CPU 时间和内存占用之间的关系。

## 复现

环境要求：Linux、支持 C++17 的 g++、GNU make、Python 3。测量进程组 RSS 时读取 `/proc`，因此不适合 macOS 原生运行。

```bash
make all
OUTDIR=results-repro bash run.sh
```

随包保留的 `results/raw/` 是本次实测结果，默认输出目录 `results` 不会被覆盖；因此复现新矩阵时使用 `results-repro` 或其他尚不存在 `raw/` 的目录。只复核已有结果时，直接运行下一节的汇总与校验命令。

默认矩阵为 48 个测试，每个测试执行 50,000 轮固定计算并分配 4 MiB 内存；worker 数为 `1 2 4 6 8 12 16 24`，每档 3 轮。奇数轮按升序执行，偶数轮按降序执行，降低固定执行顺序与时间漂移的耦合。可通过环境变量缩小或调整矩阵：

```bash
WORKERS="1 2 4 16" ROUNDS=3 TESTS=48 OUTDIR=results-new bash run.sh
```

`OUTDIR/raw/` 保存每次运行的 `run-*.tsv` 与逐测试 `tests-*.tsv`，`expected-signatures.tsv` 是矩阵前生成的固定签名清单。`summary.tsv` 与 `test-latency.tsv` 由原始 TSV 重新汇总。`negative/` 包含两个阴性对照：一个测试以退出码 2 失败，另一个测试返回被改动的签名；runner 必须以状态 1 拒绝，并分别增加失败数或签名不符数。

只重新汇总已有结果：

```bash
bash tools/overview.sh results
python3 tools/verify.py results
```

## 本次实测摘要

2026-12-16 在 Ubuntu 24.04.5、g++ 13.3.0、12 个可见 CPU 的共享 Docker 环境中得到以下中位数。每档 3 轮，每轮 48 个测试。

| worker | makespan ms | 测试/秒 | p50 ms | p95 ms | RSS 采样峰值 MiB |
|---:|---:|---:|---:|---:|---:|
| 1 | 5637.6 | 8.514 | 117.1 | 120.9 | 7.4 |
| 2 | 2901.0 | 16.546 | 120.7 | 124.4 | 14.7 |
| 4 | 1532.6 | 31.318 | 127.1 | 131.4 | 29.1 |
| 6 | 1132.1 | 42.400 | 140.7 | 142.7 | 43.9 |
| 8 | 940.7 | 51.025 | 154.3 | 160.5 | 58.7 |
| 12 | 824.0 | 58.254 | 186.6 | 237.9 | 88.8 |
| 16 | 825.6 | 58.136 | 254.3 | 339.2 | 118.2 |
| 24 | 845.9 | 56.742 | 352.7 | 540.2 | 176.1 |

24 次正常运行共 1152 次测试执行，失败和签名不符均为 0，聚合摘要均为 `e3ce10391a737d5f`。两个阴性对照分别验证退出失败和正常退出但签名错误都会被拒绝。共享宿主存在其他负载，这些数值不是硬件理论上限，也不能直接外推到真实 RTL 仿真。

## 指标口径

- `makespan_ms`：第一批子进程启动前到最后一个子进程被回收的整组墙钟，包含 fork/exec、排队和等待。
- `throughput_tests_s`：测试数除以整组墙钟。
- `wall_ms`：单个测试从派发至回收的墙钟，包含 CPU 等待，不只是用户态计算。
- `cpu_cores`：所有已回收子进程的用户态与内核态 CPU 时间之和除以 makespan。
- `rss_peak_sampled_kib`：运行期间每 20ms 读取各子进程 `/proc/<pid>/statm` 的 RSS 总和峰值；共享页在各进程 RSS 中重复计数，采样也会漏掉两次采样之间的瞬时峰值。
- `rss_slot_envelope_kib`：每个 worker 槽位历史最大 `ru_maxrss` 之和，是同一时刻所有在跑子进程 RSS 总和的保守上界，不是实测的同一时刻峰值。
- 分位数采用最近秩法，先在每轮 48 个测试内计算 p50/p95，再对各轮结果取中位数。

结果只代表这组 CPU 密集、小热 working set、无共享测试数据的代理进程。它不能代替真实 RTL 仿真的编译模型、IO、波形、许可证和测试时长分布，也不是宿主机硬件的理论性能上限。容器可能与其他工作负载共享 CPU，跨机器比较时应保留 `environment.txt` 并重新测量。
