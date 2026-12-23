# XO-046 xv6 新增系统调用全链路实验（sysinfo）

固定提交 `fa2ddcb7ca87a77af579380a6eafd5aff163b44f`，镜像 `geek-eda:xv6`。从零注册 27 号系统调用 `SYS_sysinfo`：内核侧新增 `kalloc_freepages()`、`proc_used_count()` 与 `sys_sysinfo()`，经 `syscall.h` / `syscall.c` 挂表，用户侧补 `user.h`、`usys.pl` 与 `Makefile`，写 `sysinfoprobe.c` 实测：

- S1：`sys_sbrk(32768, 1)` 急切扩容 8 页、再收缩 8 页，空闲页精确 -8 / +8；
- S2：`fork()` 子进程空闲页 -10、进程数 +1，`wait()` 回收后账本归位；
- S3：`copyout` 对未映射低地址 `0x1234` 走懒页补零返回 0，对 `TRAPFRAME` 地址 `0x3fffffe000` 返回 -1；
- S4：`pause(15)` 后 `uptime` 单调增长 ≥15 tick；
- 回归：扩展内核上 `usertests` CPUS=1 全量 66 项 OK + `ALL TESTS PASSED`。

## 复现

```bash
./run.sh
python3 verify_results.py results
```

`run.sh` 在 `/opt/xv6` 的临时副本上打补丁、构建、跑 `sysinfoprobe` 与 `usertests` 两轮 `-smp 1` 串口会话，最后还原临时副本并核对 `/opt/xv6` 与副本 diff 均为空。`verify_results.py` 输出 `checks=42 errors=0`。

## 文件

- `xv6-sysinfo.patch`：27 号系统调用全链路补丁
- `sysinfoprobe.c`：用户态探针
- `qemu_driver.py`：可配置命令的串口管道驱动
- `experiment.sh` / `run.sh`：容器构建、两轮跑测与还原
- `verify_results.py`：离线校验
- `results/`：环境、源码快照、探针日志、usertests 日志、还原校验与 `upstream-*.diff`
