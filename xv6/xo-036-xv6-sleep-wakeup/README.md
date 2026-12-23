# XO-036 xv6 sleep/wakeup 通道分类计数实验

固定提交 `fa2ddcb7ca87a77af579380a6eafd5aff163b44f`，镜像 `geek-eda:xv6`，`-smp 1` 串口会话。给内核加 24 项只读 sleep/wakeup 计数器与 `SYS_slpstat 26`，按通道地址分为 `PIPE_W` / `PIPE_R` / `CONS` / `WAIT` / `OTHER` 五类，实测四类场景：

- S1：512 B 满管写者睡眠、读者唤醒后补写 600 B；
- S2：三个读者同通道 `PIPE_R` 睡眠，一次 `wakeup` 唤醒三人（惊群）；
- S3：`wait()` 在父进程指针通道上睡眠，子进程 `kexit` 唤醒并回收。

## 复现

```bash
./run.sh
python3 verify_results.py results
```

`run.sh` 会记录宿主机与容器环境、给 `/opt/xv6` 的临时副本打补丁、构建并跑一次 QEMU 串口会话，最后还原临时副本并核对 `/opt/xv6` 与副本 diff 均为空。`verify_results.py` 按 `kernel/proc.c`、`kernel/pipe.c` 与 `sleepprobe.c` 推导每帧不变量和六段通道增量，输出 `checks=172 errors=0`。

## 文件

- `xv6-slpstat.patch`：内核只读计数补丁（含 `SYS_slpstat 26`）
- `sleepprobe.c`：三场景用户态探针
- `qemu_driver.py`：串口管道驱动
- `experiment.sh` / `run.sh`：容器构建、跑测与还原
- `verify_results.py`：离线校验
- `results/`：环境、源码快照、串口日志、探针日志、还原校验、`upstream-*.diff`
