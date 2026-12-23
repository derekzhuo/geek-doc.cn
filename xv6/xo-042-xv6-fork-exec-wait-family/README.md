# XO-042 xv6 fork / exec / wait / exit 生命周期实测

固定提交 `fa2ddcb7ca87a77af579380a6eafd5aff163b44f`，镜像 `geek-eda:xv6`，`-smp 1` 串口会话。给 `kernel/proc.c` 的 `kfork/kexit/kwait` 与 `kernel/sysfile.c:sys_exec` 挂只读计数与 `SYS_fktstat 33`，用四段场景五帧快照对照进程三件套各自改什么、保留什么：

- `fork` 每次调用 +1，`last_fork_pid` 记录最新子进程 pid；`exec` 成功只替换进程映像，pid 不变（`last_fork_pid == last_exec_pid`）；
- `exec` 返回值为 `argc`（echo 为 2、fktprobe 为 1），失败返回 -1（`4294967295`）；`exec("nosuch")` 在 `kexec` 路径失败，只让 `exec_fail +1`，`exec_arg_fail` 保持 0；
- `wait` 成功回收时 `wait_reaped +1` 并记录 `last_wait_pid/last_wait_status`，无子进程时 `wait_nokid +1` 且不覆盖 `last_wait_*`；xv6 的 `xstate` 是原始 status（`exit(7)` 直接得到 7）；
- `exit` 与 `wait_reaped` 在每帧相等（每个子进程都在 `wait` 返回前被回收）；子进程不调 `exec` 直接 `exit` 时，exec 计数保持不变。

`verify_results.py` 按 `kfork/sys_exec/kexit/kwait` 源码语义离线校验 163 项全过。

## 复现

```bash
./run.sh
python3 verify_results.py results
```

`verify_results.py` 输出 `checks=163 errors=0`。

## 文件

- `xv6-fktstat.patch`：只读计数补丁（含 `SYS_fktstat 33`）
- `fktprobe.c`：四段用户态探针
- `qemu_driver.py` / `experiment.sh` / `run.sh`：串口驱动、构建、跑测与还原
- `verify_results.py`：离线校验
- `results/`：环境、源码快照、探针日志、串口日志、还原校验与 `upstream-*.diff`
