# XO-038 xv6 急切 fork 复制代价实验

固定提交 `fa2ddcb7ca87a77af579380a6eafd5aff163b44f`，镜像 `geek-eda:xv6`，`-smp 1` 串口会话。给 `kernel/proc.c:kfork` 与 `kernel/vm.c:uvmcopy` 加 4 项只读计数器与 `SYS_forkstat 29`，在 1 / 8 / 32 / 64 页四档用户堆尺寸上实测急切复制页数：

- 基线进程 `sz=0x4000` 贡献 4 页，每增加 n 页堆就多复制 n 页，四档分别为 5 / 12 / 36 / 68 页，合计 121 页（495,616 字节 `memmove`）；
- 每次 `fork` 固定 3 次 `filedup`（0/1/2 三个控制台 fd），0 次失败；
- 所有子进程退出并由 `wait()` 回收后计数器不漂移。

这组数据直接说明为什么 MIT 6.S081 的 COW（copy-on-write，写时复制）实验能把 `uvmcopy` 的整页 `kalloc + memmove` 推迟到真正写入时。

## 复现

```bash
./run.sh
python3 verify_results.py results
```

`verify_results.py` 输出 `checks=62 errors=0`。

## 文件

- `xv6-forkstat.patch`：只读计数补丁（含 `SYS_forkstat 29`）
- `forkprobe.c`：四档用户堆尺寸探针
- `qemu_driver.py` / `experiment.sh` / `run.sh`：串口驱动、构建、跑测与还原
- `verify_results.py`：离线校验
- `results/`：环境、源码快照、探针日志、串口日志、还原校验与 `upstream-*.diff`
