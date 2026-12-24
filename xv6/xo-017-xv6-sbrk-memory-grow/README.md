# XO-017 xv6 sbrk 内存增长与收缩实测

固定提交 `fa2ddcb7ca87a77af579380a6eafd5aff163b44f`，镜像 `geek-eda:xv6`，`-smp 1` 串口会话。给 `sys_sbrk` / `growproc` / `uvmalloc` / `uvmdealloc` / `vmfault` 挂 30 项只读计数（21 项累计 + 9 项 `cur_sz`/`last_*`），新增 `SYS_sbrkstat 35` 读计数与 `SYS_sbrkpt 36` 转储原始 PTE：探针 `sbrkprobe` 在堆起点 `B=0x5000` 上拍 F0–F16 共 17 帧：

- F1 `sbrk(4096)` 分配 1 页；F2 `sbrk(100)` 再分配 1 页（从 `PGROUNDUP(0x6000)` 起映射）；F3 再 `sbrk(100)` 落在已映射页内，`uvmalloc_calls` +1 但 `pages_alloc` +0、PTE 不变；
- F5 `sbrk(-100)` 同页内不释放（`dealloc_noop+1`）；F6 `sbrk(-4096)` 释放 1 页（`0x6000` 解除映射）；F7 回到 `0x5000` 释放最后一页；F8 `sbrk(-1)` 把 `sz` 降到非页对齐的 `0x4FFF` 且不释放页（`dealloc_noop+1`），F9 `sbrk(1)` 回到 `0x5000` 且 0 页；
- F10 `sbrklazy(8192)` 只抬 `sz` 到 `0x7000`（`lazy_path+1`，`growproc` / `uvmalloc` / `pages_alloc` 全不动）；F11 触碰 `0x5000` 与 `0x6000` 两页触发 2 次 `vmfault`（`fault_pages+2`，`last_fault_va=0x6000`），PTE 由 `0x...17` 变 `0x...D7` 并出现 A/D 位，物理页 ppn 分别复用 F1/F2 的 `0x87F32` 与 `0x87F24`；F12 `sbrk(-4096)` 把缺页补出的 `0x6000` 页收回（`dealloc_pages+1`），`0x5000` 保留；
- F13 `sbrk(64 MiB)` 一次映射 16384 页（`pages_alloc +16384`），尾字节写入 `0x4005FFF` 成功；F14 `sbrk(120 MiB)` 在 `kalloc_fail=1`（`grow_alloc_fail=1`、`sysfail=1`）处失败，把本次已分配的 16086 页整批回滚（`rollback_pages=16086`、`last_freed=16086`、`dealloc_pages +16086`），`sz` 保持 `0x4006000` 不变，`0x5000`、`0x6000`、`0x7000` 与尾页仍映射；F15 `sbrk(-64 MiB)` 收回 16384 页；F16 `sbrk(-4096)` 收回最后 1 页，堆页表全空；
- 全程 `sys_sbrk` 返回 -1 共 1 次，`lazy_wrap_fail` / `lazy_limit_fail` / `grow_limit_fail` / `map_fail` / `fault_fail` 均 0（`n` 是 `int`，一步跨不到 `TRAPFRAME` 与 64 位回绕边界）；逐帧 `calls == eager_path + lazy_path + shrink_path`、`grow_calls == eager_path + shrink_path`、`sysfail == lw+ll+gl+ga`、`kf+mf == ga` 成立；终值 `pages_alloc 52→32522`、`fault_pages 2`、`dealloc_pages 32474`，净活页 `32472 + 2 - 32474 = 0` 与 F16 页表转储全空一致。

`verify_results.py` 按 `sys_sbrk/growproc/uvmalloc/uvmdealloc/vmfault` 源码语义离线校验 959 项全过。

## 复现

```bash
./run.sh
python3 verify_results.py results
```

`verify_results.py` 输出 `checks=959 errors=0`。

## 文件

- `xv6-sbrkstat.patch`：只读计数与两个观测调用补丁（9 文件 +171/−6，含 `SYS_sbrkstat 35`、`SYS_sbrkpt 36` 与 `kernel/sbrkstat.h`）
- `sbrkprobe.c`：F0–F16 十七帧探针（eager 增长、页内续增、页内与跨页收缩、亚页负增长、lazy 增长与缺页补页、64 MiB 大块、120 MiB OOM 回滚与缩回）
- `qemu_driver.py` / `experiment.sh` / `run.sh`：串口驱动、构建、跑测与还原
- `verify_results.py`：离线校验
- `results/`：环境、源码快照、探针日志、摘要、串口日志、还原校验与 `upstream-*.diff`

教程：https://geek-doc.cn/xv6/intermediate/xv6-sbrk-memory-grow.html
