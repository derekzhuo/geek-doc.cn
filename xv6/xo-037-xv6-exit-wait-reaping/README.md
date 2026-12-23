# XO-037 xv6 exit / wait / 僵尸回收与孤儿过继实验

固定提交 `fa2ddcb7ca87a77af579380a6eafd5aff163b44f`，镜像 `geek-eda:xv6`，`-smp 1` 串口会话。给 `kernel/proc.c` 加 9 项只读计数器与 `SYS_reapstat 28`，另读当前 `ZOMBIE` 数与占用中 `proc` 槽位数（合计 11 项），三组场景：

- S1：三个子进程退出而父进程不 `wait`，僵尸占用 3 槽，随后逐一回收归位；
- S2：子进程带着未关闭的 `README` fd 退出，`kexit` 逐槽 `fileclose`（4 次）+ `iput(cwd)`；
- S3：父进程先于孙进程退出，`reparent()` 把孙进程过继给 `init`，由 init 的 `wait()` 回收。

## 复现

```bash
./run.sh
python3 verify_results.py results
```

`verify_results.py` 校验每帧不变量（`exit == zombie == freeproc + zombie_now`、`wait_reaped == freeproc` 等）与四段精确增量，输出 `checks=92 errors=0`。

## 文件

- `xv6-reapstat.patch`：内核只读计数补丁（含 `SYS_reapstat 28`）
- `reapprobe.c`：三场景用户态探针
- `qemu_driver.py` / `experiment.sh` / `run.sh`：串口驱动、构建、跑测与还原
- `verify_results.py`：离线校验
- `results/`：环境、源码快照、探针日志、串口日志、还原校验与 `upstream-*.diff`
