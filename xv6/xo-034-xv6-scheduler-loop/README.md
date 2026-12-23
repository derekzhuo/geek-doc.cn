# XO-034 xv6 scheduler 调度循环实测

固定提交 `fa2ddcb7ca87a77af579380a6eafd5aff163b44f`，镜像 `geek-eda:xv6`，`-smp 1` 串口会话。给 `kernel/proc.c:scheduler()` 挂 15 项只读计数与 `SYS_schstat 31`，用三场景六帧快照量化单核调度循环：

- `scheduler()` 每轮扫满 64 个 `proc` 槽，但 `swtch()` 切回用户进程后，`sched()` 会把调度器交回 `swtch()` 返回点，从上次中断的槽位继续往下扫；因此 `scan` 并不等于 `rounds × 64`，而是严格满足 `scan == 64 × (active + wfi) + (last_slot + 1)`、`rounds == active + wfi + 1`；
- S1 三个等价 `pause(15)` 子进程落在槽 3/4/5，各自在 `s1_live` 与 `s1_reaped` 两个窗口里都拿到完全相等的 5 次与 11 次调度，说明逐槽扫描配合 `swtch` 续扫确实给出近似轮转的公平性；
- S2 两个存活子进程中 `pause(10)` 的槽 4 比 `pause(5)` 的槽 3 多拿调度次数；S3 只剩父进程可运行时，槽 0/1/3/4/5 计数全部不动，只有父进程槽 2 每次 `pause(1)` 各 +1。

`verify_results.py` 按 `scheduler()` 源码不变量离线校验 189 项全过；所有计数只读，不改任何调度与锁语义。

## 复现

```bash
./run.sh
python3 verify_results.py results
```

`verify_results.py` 输出 `checks=189 errors=0`。

## 文件

- `xv6-schstat.patch`：只读计数补丁（含 `SYS_schstat 31`）
- `schprobe.c`：三场景用户态探针
- `qemu_driver.py` / `experiment.sh` / `run.sh`：串口驱动、构建、跑测与还原
- `verify_results.py`：离线校验
- `results/`：环境、源码快照、探针日志、串口日志、还原校验与 `upstream-*.diff`
