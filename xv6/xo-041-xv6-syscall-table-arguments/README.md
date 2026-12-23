# XO-041 xv6 系统调用表与取参实测

固定提交 `fa2ddcb7ca87a77af579380a6eafd5aff163b44f`，镜像 `geek-eda:xv6`，`-smp 1` 串口会话。给 `kernel/syscall.c:syscall()` 与 `argint/argaddr/argstr` 挂只读计数与 `SYS_argstat 32`，用五段场景六帧快照核对分发与取参：

- 已知调用按 `a7` 索引 `syscalls[]`：`write(1,"ARG",3)` 捕获到 `last_wfd=1 / last_wlen=3 / last_wret=3`，`getpid` 三次 +3，`open/read/close` 各 +1；
- `argstr` 是三种取参里唯一有失败路径的：坏路径指针 `0x3fffffe000` 让 `argstr +1`、`argstr_fail +1` 且 `open` 返回 -1；
- 未注册的调用号 99 走 unknown 分支：`unknown +1`、`handled` 不增、打印 `unknown sys call 99` 并返回 -1；`dispatch - handled - unknown` 在六帧保持同一常数（当前调用在途 + 启动期已退出进程）。

`verify_results.py` 按 `syscall()`/`argint`/`argaddr`/`argstr` 源码语义离线校验 160 项全过。

## 复现

```bash
./run.sh
python3 verify_results.py results
```

`verify_results.py` 输出 `checks=160 errors=0`。

## 文件

- `xv6-argstat.patch`：只读计数补丁（含 `SYS_argstat 32`）
- `argprobe.c`：五段用户态探针（含原始 `ecall 99`）
- `qemu_driver.py` / `experiment.sh` / `run.sh`：串口驱动、构建、跑测与还原
- `verify_results.py`：离线校验
- `results/`：环境、源码快照、探针日志、串口日志、还原校验与 `upstream-*.diff`
