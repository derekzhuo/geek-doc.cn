# XO-032 xv6 allocproc 槽位扫描与 pid 分配实验

固定提交 `fa2ddcb7ca87a77af579380a6eafd5aff163b44f`，镜像 `geek-eda:xv6`，`-smp 1` 串口会话。给 `kernel/proc.c:allocproc` 加 9 项只读计数与 `SYS_allocstat 30`，用户态探针在三个场景下观测最低 UNUSED 槽扫描、pid 单调分配与 trapframe / pagetable 初始化：

- 启动基线 `calls=4, scan=9, hit=4, last_slot=2, last_pid=4`：槽 0/1/2 被 init、shell 与探针自身占用，扫描从 `proc[0]` 起步；
- S1 四个短命子进程逐个 `wait()` 回收，每次都命中槽 3，`scan` 固定 +4，`last_pid` 依次 5→8；
- S2 两个子进程同时存活，分别落在槽 3 与槽 4，`scan` 增量 `4+5=9`，`last_pid` 到 10；回收后计数不漂移；
- S3 再 fork 时重新命中最低空闲槽 3（`scan` +4，`last_pid=11`），说明 `allocproc` 不做槽位复用队列，而是线性扫描。

全程 `hit == pid == trapframe == pagetable == calls`、`fail == 0`，证明 `pid_lock` 保护下的 `nextpid++` 与两段资源初始化一一配对。

## 复现

```bash
./run.sh
python3 verify_results.py results
```

`verify_results.py` 输出 `checks=176 errors=0`。

## 文件

- `xv6-allocstat.patch`：只读计数补丁（含 `SYS_allocstat 30`）
- `allocprobe.c`：三场景用户态探针
- `qemu_driver.py` / `experiment.sh` / `run.sh`：串口驱动、构建、跑测与还原
- `verify_results.py`：离线校验
- `results/`：环境、源码快照、探针日志、串口日志、还原校验与 `upstream-*.diff`
