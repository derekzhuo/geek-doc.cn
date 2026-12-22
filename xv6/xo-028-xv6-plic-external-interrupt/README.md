# xv6 PLIC 外部中断实测（寄存器读数与 virtio 磁盘中断）

**对应教程**：https://geek-doc.cn/xv6/intermediate/xv6-plic-external-interrupt.html

固定提交 `fa2ddcb7ca87a77af579380a6eafd5aff163b44f`，镜像 `geek-eda:xv6`。新增只读系统调用 `plicstat(idx)`（`SYS_plicstat 25`），读出 PLIC 寄存器与 6 项只读计数；用户程序 `plicprobe` 做一组真实文件写读删触发 virtio 磁盘中断做 before/after 对照。

## 插桩点

- `kernel/plic.c`：`plic_claim()` 读 `PLIC_SCLAIM(hart)` 计 `plic_claim_cnt`，`plic_complete()` 写回同一寄存器计 `plic_complete_cnt`。
- `kernel/trap.c`：`devintr()` 外部中断分支入口计 `devintr_ext_cnt`，UART 分支计 `devintr_uart_cnt`，VIRTIO 分支计 `devintr_virtio_cnt`。
- `kernel/virtio_disk.c`：`virtio_disk_intr()` 入口计 `virtio_intr_cnt`。
- `kernel/sysproc.c`：`sys_plicstat(idx)` 的 0–4 号读 `PLIC_PRIORITY`（10 号、1 号、2 号）、`PLIC_SENABLE(hart)`、`PLIC_SPRIORITY(hart)`，5–10 号返回计数器。
- `user/plicprobe.c`：读 `before` 快照，`open("xo028tmp", O_CREATE | O_RDWR)` 写 27 字节并关闭，只读打开读回并打印 `XO028_FILE n=27`，`unlink` 删除，再读 `after` 快照与 `XO028_DONE`。

## 运行

```bash
./run.sh
python3 verify_results.py results
```

`run.sh` 在容器内把 `/opt/xv6` 复制到 `/tmp/xv6-xo028`，应用 `xv6-plicstat.patch`、拷入 `user/plicprobe.c`，构建 `kernel/kernel` 与 `fs.img` 后用 `qemu_driver.py` 驱动；结束后还原临时副本并保存空的 `upstream-before.diff` / `upstream-after.diff`。`verify_results.py` 离线核对 163 项。

## 关键结果

`results/plicstat.log` 共 22 行，与 `run1.log` 第 32–55 行逐字一致：

| id | 名称 | before | after | 增量 |
|---:|---|---:|---:|---:|
| 0 | prio_uart | 1 | 1 | 0 |
| 1 | prio_virtio | 1 | 1 | 0 |
| 2 | prio_unused | 0 | 0 | 0 |
| 3 | senable | 1026 | 1026 | 0 |
| 4 | threshold | 0 | 0 | 0 |
| 5 | plic_claim | 720 | 1347 | +627 |
| 6 | plic_complete | 720 | 1347 | +627 |
| 7 | devintr_ext | 720 | 1347 | +627 |
| 8 | devintr_virtio | 49 | 78 | +29 |
| 9 | devintr_uart | 671 | 1269 | +598 |
| 10 | virtio_intr | 49 | 78 | +29 |

要点：两次快照里 MMIO 读数不变（1、1、0、1026、0，其中 1026 = 0x402 即 bit1 与 bit10）；两次快照与增量都满足 `plic_claim == plic_complete == devintr_ext`、`devintr_virtio == virtio_intr`、`devintr_ext == devintr_virtio + devintr_uart`（627 = 29 + 598）；文件写读删期间 virtio 与 virtio_intr 各加 29，uart 加 598 来自身份打印与串口输出。

## 文件

- `xv6-plicstat.patch`：10 个文件 53 插入（`plic.c`、`trap.c`、`virtio_disk.c`、`defs.h`、`syscall.h/c`、`sysproc.c`、`user/user.h`、`user/usys.pl`、`Makefile`），不含 `user/plicprobe.c`。
- `plicprobe.c`、`qemu_driver.py`、`run.sh`、`experiment.sh`、`verify_results.py`。
- `results/`：`run1.log`（59 行）、`plicstat.log`（22 行）、`environment.log`、`source-snapshot.txt`、`restore-check.txt`、`commit.txt`、空的 `upstream-before.diff` / `upstream-after.diff`。
