# 仿真日志 stdio 缓冲与崩溃保留实验

**对应教程**：https://geek-doc.cn/tools/disk/simulator-stdout-buffered-log-throughput.html （上线后生效）

## 实验要回答的问题

同样的 scoreboard 日志内容，在格式化后分别经过默认 stdio 缓冲、逐行 `fflush`、64KiB
显式块缓冲和仅关键事件刷新，墙钟时间与 `write` 调用有什么差别？进程被 `SIGKILL` 突然终止时，
文件里能保留多少条完整记录，是否会留下半行？

## 目录结构

```text
cpp/scoreboard_log.cpp   固定格式日志、五种写入策略与末尾 SIGKILL 注入
scripts/run_matrix.py    正常性能矩阵、独立 write 调用审计、崩溃保留矩阵
scripts/verify.py        校验轮次、输出哈希、计数关系、崩溃信号和证据文件
results/raw/             本次 Ubuntu 24.04 / glibc 2.39 的汇总数据与尾部样例
```

完整日志只在容器原生 `/tmp` 中临时生成，用于比较 SHA256 和逐行核对；校验后删除。
仓库保留每个进程一行的 CSV、环境信息、崩溃尾部最后一条完整记录和矩阵摘要。
`normal-runs.csv` 的 `buffer_bytes` 是命令行配置值；只有 `fixed` 和 `critical` 调用
`setvbuf`，不能把该列当成其余三种模式实测到的 stdio 缓冲区大小。

## 五种模式

| 模式 | 行为 |
|---|---|
| `format` | 执行相同的 `snprintf`、签名字节遍历和字节计数，但不调用 `fwrite` |
| `default` | 不修改 stdio 缓冲设置；stdout 由父进程重定向到普通文件 |
| `line` | 每条记录 `fwrite` 后调用 `fflush(stdout)`，不调用 `fsync` |
| `fixed` | 为 stdout 显式设置 64KiB 缓冲区，正常结束时 `fclose` |
| `critical` | 同样使用 64KiB 缓冲区，只在周期性 ERROR 和最后的 ASSERT 事件后 `fflush` |

正常矩阵每次生成 200,000 条、每条 120 字节的记录，五轮并轮换模式顺序。性能轮次不使用
strace。系统调用审计单独运行 10,000 条记录，另含一组 pty 上的默认缓冲行为。

崩溃矩阵在 100,003、100,017、100,033 和 100,501 条记录的最后一条强制生成 ASSERT，
随后立即 `kill(getpid(), SIGKILL)`。父进程 `wait4` 返回后重新读取文件，按独立实现的
预期格式逐行核对。`missing_complete = attempted - visible_complete`，其中可能包含一条
只有部分字节的事件；`partial_bytes` 单独记录末尾未形成换行的字节数。

## 复现方式

需要 Linux、C++17 编译器、Python 3、strace 和 util-linux 的 `script`。在本目录执行：

```bash
docker run --rm -v "$PWD:/work" -w /work ubuntu:24.04 bash -lc '
  apt-get update &&
  DEBIAN_FRONTEND=noninteractive apt-get install -y \
    g++ python3 strace util-linux &&
  python3 scripts/run_matrix.py --results results/reproduced &&
  python3 scripts/verify.py --results results/reproduced
'
```

结果目录必须为空或不存在，避免覆盖已有证据。完整矩阵的默认参数为 `--rounds 5`、
`--events 200000`、`--syscall-events 10000`，可用 `--work` 指定临时日志目录。
若 `/tmp` 空间不足，请把 `--work` 指向能够容纳一份约 24MiB 日志和审计 trace 的文件系统。

快速冒烟可以缩小规模并减少崩溃点：

```bash
python3 scripts/run_matrix.py \
  --results results/smoke \
  --rounds 1 --events 1000 --syscall-events 500 \
  --crash-points 103,117
python3 scripts/verify.py --results results/smoke
```

`verify.py` 会从 `manifest.json` 读取轮次、事件数和崩溃点，因此也能校验这组小规模结果；
它仍会检查输出一致性、信号 9、计数关系，以及块缓冲组确实观察到尾部缺失。

## 测量边界

- 这是受控 C++ scoreboard 日志模型，不是某个 Verilog/UVM 仿真器的直接基准。仿真器的
  格式化、线程安全、文件句柄和缓冲实现可能不同，应在目标仿真器上重新测量。
- `fflush` 只把 stdio 用户态数据交给内核，不等同于 `fsync` 或 `fdatasync`。本实验的崩溃
  结论仅针对 `SIGKILL` 后、重新打开同一文件时的可见内容，不保证断电、主机崩溃或存储
  设备故障后的数据持久化。
- 崩溃点位于最后一次 `fwrite` 和该模式对应的刷新动作之后。若进程在 `write` 或刷新过程中
  被杀死，仍可能出现其他尾部状态。
- 默认缓冲大小、pty 行缓冲和实际 `write` 大小来自本次 glibc 与内核组合，不应外推为所有
  libc、操作系统和文件系统的固定行为。
- 实验未覆盖多进程写同一文件、网络文件系统、NFS 语义、日志采集 agent、波形输出和
  `fsync` 延迟；不同机器上的绝对耗时不具备直接可比性。
