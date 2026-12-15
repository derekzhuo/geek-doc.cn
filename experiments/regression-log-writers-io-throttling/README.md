# 并行回归日志写限流实验

**对应教程**：https://geek-doc.cn/tools/disk/regression-log-writers-io-throttling.html （上线后生效）

## 实验要回答的问题

CPU 计算量保持不变时，日志写入粒度、`fdatasync` 同步等待和多个 worker 并行写文件，
分别会怎样影响回归进程的墙钟时间？块设备计数与系统级 IO 等待又能说明什么、不能说明什么？

## 目录结构

```text
cpp/worker.cpp      固定 CPU 负载与五种日志写入模式
Makefile            构建 bin/worker
run.sh              矩阵驱动：并行度 × 模式 × 每 worker 日志条数，默认 3 轮
tools/aggregate.sh  把逐 worker TSV 与块设备增量汇总成 summary.tsv
tools/overview.sh   查看关键组、行数和完整性结果
tools/recompute-wa.sh  从保留的 vmstat 原始日志重算 wa 并重建汇总
results-v2/         五模式完整矩阵：逐 worker 原始数据、设备增量、完整性结果
results/            早期三模式数据，仅在本地审计保留，不与 results-v2 混合统计
```

每轮每个 worker 执行同一组固定计算，并把日志序号和计算校验值分散写入计算循环。
每行含换行共 68 字节，序号从 0 连续递增；不同模式的计算校验值应当一致。

## 五种写入模式

| 模式 | 行为 | 主要观察点 |
|---|---|---|
| `nolog` | 只计算不写文件 | 固定计算负载基线 |
| `buffered` | 内存累积，达到约 64KiB 合并一次 `write`，不主动同步 | 合并写入的系统调用与等待成本 |
| `batchsync` | 与 `buffered` 相同，但每批写入后执行 `fdatasync` | 批量持久化同步的成本 |
| `linewrite` | 每行一次 `write`，不主动同步 | 小写系统调用与页缓存写入成本 |
| `line` | 每行一次 `write`，随后 `fdatasync` | 逐行写入并等待持久化的成本 |

`line` 不是 C 标准库默认的逐行 `fprintf`，也不代表所有日志库；它是“每行写入并要求
数据落盘”的对照。`buffered` 和 `linewrite` 没有主动执行 `fdatasync`，正常退出后的文件
完整不代表崩溃或断电时最后若干秒的日志仍然存在。

## 复现方式

在本目录执行：

```bash
docker run --rm -v "$PWD:/work" -w /work geek-eda:ccache \
  env ROUNDS=3 OUTDIR=results-v2 bash run.sh

bash tools/overview.sh results-v2
```

快速运行一个小规模烟雾矩阵：

```bash
docker run --rm -v "$PWD:/work" -w /work geek-eda:ccache \
  env ROUNDS=1 WORKERS=1 LINES=1000 \
  MODES=nolog,buffered,batchsync,line,linewrite \
  OUTDIR=results-smoke bash run.sh
```

也可以用 `WORKERS="1 4 8"`、`LINES="1000 8000 64000"` 和 `DISK=vda` 调整矩阵。
`OUTDIR` 必须位于本实验目录内；脚本会在成功结束后替换指定结果目录，因此需要保留的
数据请使用新的目录名。原始日志在容器原生文件系统的 `/tmp` 中生成，校验完成后删除，
只保留每个 worker 的统计结果，不复制日志正文。

跑完会打印 `VERIFY ALL-OK` 和 `ALL DONE`。`summary.tsv` 中每个
round/mode/lines/workers 组合占一行，墙钟和 CPU 时间取组内 worker 中位数，另给最大墙钟、
总写入次数、总字节数、块设备增量与 `vmstat` 的 `wa` 均值。

## 测量口径与限制

- 每 worker 记录墙钟、`getrusage` 用户态加内核态 CPU 时间、写调用数、写字节、计算校验值和实际日志条数。
- 每组运行前后读取 `/proc/diskstats` 指定设备，记录写完成数、写扇区和写毫秒增量。
- `vmstat 1` 后台采样，跳过表头和开机以来均值，只使用第 4 行起的间隔样本；没有有效采样时 `wa_avg=NA`，不能解释成 0。`results-v2/` 保留本次 117 份原始采样，可直接运行 `bash tools/recompute-wa.sh results-v2` 复核；该脚本也适用于其他仍保留 `vmstat-*.log` 的结果目录，重新运行矩阵会生成这些采样。
- 完整性检查包括每个日志文件的行数、`seq=0..N-1` 连续性和固定行长，以及同轮同 worker 在各模式下的计算校验值一致性。
- `diskstats` 是整块设备视角，`wa` 是系统视角；同一宿主机或虚拟机中的其他进程也可能贡献计数，不能全部归因于某个 worker。
- Docker Desktop 的 `vda`、容器 overlayfs 与裸机文件系统、企业级 SSD 的行为不同；结论用于区分写入粒度和同步方式，不应直接外推成其他机器的固定耗时或 IOPS 上限。
- 三轮结果用于观察波动，不替代长时间重复实验，也不测量崩溃一致性、日志库锁竞争、网络文件系统或日志采集 agent 的影响。
