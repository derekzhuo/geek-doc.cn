# 仿真日志轮转与磁盘写满实验

**对应教程**：https://geek-doc.cn/tools/disk/simulation-log-rotation-disk-full-test.html （上线后生效）


这个实验用固定 256 字节记录模拟回归日志，所有场景统一使用 200 微秒记录间隔（目标上限 5,000 条/s），在 8MiB tmpfs 中比较无轮转、保留三份归档的按大小轮转，以及运行中由外部 `truncate` 清空。另设两个 Shell 重定向对照，分别覆盖 inode 耗尽导致打开失败、数据块耗尽导致写入失败。

## 复现

需要 Linux、C17 编译器、Python 3、Bash 和 Docker。容器必须允许使用 `--tmpfs /log:rw,size=8m,nr_inodes=32`；实验脚本会确认 `/log` 确实是 tmpfs，再清理其中的实验文件，不会清理其他目录。

```bash
# 使用 Ubuntu 24.04 镜像，脚本会安装 gcc 和 python3
bash run-docker.sh results/reproduced

# 已有含 gcc/python3 的本地镜像时
IMAGE=local-ubuntu-tools:24.04 bash run-docker.sh results/reproduced

# 只复核随包保留的结果
python3 verify.py --results results/raw
```

结果目录必须为空。每次运行包含 50,000 条计划记录，在序号 5,000 和 24,000 的记录写完后暂停（分别为第 5,001 和 24,001 条），由驱动读取 `/proc/<pid>/fdinfo/<fd>`、文件大小和文件区间。截断组在序号 24,000 的记录写完后由父进程调用 `os.truncate`，随后放行子进程。

## 本次结果

环境：Ubuntu 24.04.5、gcc 13.3.0、Python 3.12.3、Bash 5.2.21、内核 6.5.11-linuxkit；tmpfs 8MiB，`nr_inodes=32`。

| 场景 | 仿真/Shell/驱动退出码 | 成功记录 | 主要结果 |
|---|---:|---:|---|
| `none-fatal` | 43 / 43 / 43 | 32,768 | 第 32,769 条遇到 ENOSPC，文件恰好 8,388,608 字节 |
| `none-ignore` | 0 / 0 / 0 | 32,768 | 后续 17,232 条均失败，仍打印计划循环完成 |
| `rotate` | 0 / 0 / 0 | 50,000 | 当前加三份归档共 3,362,816 字节，当前文件含最终 ASSERT |
| `truncate-append` | 0 / 0 / 0 | 50,000 | 最终 6,655,744 字节，从偏移 0 重写，无空洞 |
| `truncate-offset` | 0 / 0 / 0 | 50,000 | 逻辑大小 12,800,000 字节，实际分配约 6.35MiB，前部为空洞 |

43 是本实验仿真器对日志错误选择的退出码，不是 ENOSPC 的通用 Shell 返回码；ENOSPC 的 errno 为 28。

`verify.py` 共执行 57 项检查，覆盖退出码、原始 stdout 对拍、errno、文件大小边界、首尾序号、轮换上界、截断前后的描述符位置、稀疏区间、重定向阴性对照和清理结果。`results/raw` 保留汇总 JSON、环境信息、各进程 stdout/stderr、暂停点状态和最终文件清单；不保留完整大日志。

## 代码边界

- `sim_log.c` 直接调用 `write`，不经过 stdio，因此本实验不测量用户态缓冲在 `fflush` 或 `fclose` 时才暴露的错误。
- 轮转在写前检查 1MiB 阈值，归档名为 `sim.log.1` 至 `sim.log.3`；这是一种具体实现，不代表所有日志库的命名和保留策略。
- 截断是外部进程对仍打开的文件调用 `truncate`，不是进程内 reopen，也不是日志库的 copytruncate。
- 合成记录用于固定输入和精确计算偏移，不代表任何商业仿真器的日志格式、写入频率或错误处理。
