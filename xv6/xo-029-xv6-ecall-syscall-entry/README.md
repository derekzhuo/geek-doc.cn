# xv6 ecall 系统调用入口实测（GDB 断点：a7 与参数寄存器 → uservec → syscall）

**对应教程**：https://geek-doc.cn/xv6/intermediate/xv6-ecall-syscall-entry.html

固定提交 `fa2ddcb7ca87a77af579380a6eafd5aff163b44f`，镜像 `geek-eda:xv6`。只用 GDB 内核符号与用户 `ecall` 指令断点，观察四个系统调用从用户桩到 `syscall()` 的硬件陷入过程。

## 做法

- `xv6-ecallprobe.patch`：在 `Makefile` 的 `UPROGS` 末尾追加 `$U/_ecallprobe\`。
- `ecallprobe.c`：依次调用 `getpid()`、`write(1, "XO029\n", 6)`、`open("xo029tmp", O_CREATE | O_RDWR)`、`close(fd)`，再 `unlink` 与 `exit`。
- `gdb-ecall.gdb`：attach 后先只设 `kexec` 断点，串口喂入 `ecallprobe\n`；进入 `kexec` 后删掉它，改用 `nm`/`objdump` 得出的四个 `ecall` 地址断点，并加 `uservec`（`0x3ffffff000`）与 `syscall()` 断点。
- `experiment.sh`：应用补丁、编译、解析 `user/_ecallprobe` 的四个 `ecall` 地址、用它们替换 GDB 模板占位符，然后先启动 QEMU（`-s` 开 gdbstub），等 shell 提示符后运行 `gdb-multiarch -q -x ...`。

## 运行

```bash
./run.sh
python3 verify_results.py results
```

`run.sh` 在容器内把 `/opt/xv6` 复制到 `/tmp/xv6-xo029`，应用补丁并构建 `kernel/kernel` 与 `fs.img`；结束后还原临时副本并保存空的 `upstream-before.diff` / `upstream-after.diff`。`verify_results.py` 离线核对 162 项。

## 关键结果

四个用户桩的 `ecall` 地址：`getpid` `0x35e`、`write` `0x2fe`、`open` `0x31e`、`close` `0x306`。

| 调用 | a7 | 参数（a0/a1/a2） | ecall 时 pc | 陷入后 sepc | 陷入后 scause | trapframe epc |
|---|---:|---|---:|---:|---:|---:|
| getpid | 11 | 1 / 0x3fe0 / 0x202b | 0x35e | 0x35e | 0x8 | 0x362 |
| write | 16 | 1 / 0x8c0 / 6 | 0x2fe | 0x2fe | 0x8 | 0x302 |
| open | 15 | 0x8c8 / 0x202 / 6 | 0x31e | 0x31e | 0x8 | 0x322 |
| close | 21 | 3 / 0x202 / 6 | 0x306 | 0x306 | 0x8 | 0x30a |

每次 `ecall` 执行后 CPU 停在 `uservec` 入口 `0x3ffffff000`：`a0`–`a7` 原样保留，`sepc` 等于 ecall 地址，`scause=0x8`、`stval=0`、`sstatus` 的 SPP 位为 0（来自 U 态），`satp=0x8000000000087f25`（仍是用户页表）。到 `syscall()` 入口时 `pid=3 name=ecallprobe`，`trapframe->epc` 已加 4 指向 `ret`，`trapframe->a7/a0/a1/a2` 与陷入前寄存器一致；`write` 的 `a1` 指向 `"XO029\n"`，`open` 的 `a0` 指向 `"xo029tmp"`，`close` 的 `a0=3` 是 `open` 返回的文件描述符。

## 结果文件

- `results/run1.log`：完整 GDB 会话（215 行），四个调用各自 CHECK 1–12 的前/陷阱/`syscall()` 三段记录。
- `results/serial-run1.log`：shell 启动、`ecallprobe` 输入与 `XO029` 输出。
- `results/source-snapshot.txt`、`results/environment.log`、`results/commit.txt`、`results/restore-check.txt`。
- `results/upstream-before.diff`、`results/upstream-after.diff`：均为 0 字节。
