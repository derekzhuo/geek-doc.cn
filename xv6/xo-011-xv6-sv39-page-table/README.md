# xv6 Sv39 页表手工逐级查表实验

**对应教程**：https://geek-doc.cn/xv6/intermediate/xv6-sv39-page-table.html

这份实验包要在真实的 xv6-riscv 上回答一个问题：不去调用内核里的 `walk()`，只凭用户进程的 `satp` 和 `gdb-multiarch` 读出来的 64 位 PTE 原值，能不能手工把一条虚拟地址逐级翻译成物理地址，结果与 gdb 现场读到的地址完全一致？

实验启动 QEMU `virt`（带 gdbstub），在 `usertrap` 和跳板 `userret` 处读取 pid 2（`sh`）的 `satp`，然后按 Sv39 的位段规则从根页表出发，逐级读出 L2、L1、L0 三张表里的 PTE，用脚本和手工位段运算各算一遍最终物理地址，再与 gdb 直接读该物理地址得到的内容对照。整个过程只读内存，不修改内核源码。

## 环境基线

- 镜像：`geek-eda:xv6`，ID `sha256:2dd97e02e93d44e8f4e877671b38523c827bc2544dade2564ddb40561ece521c`（Linux amd64）
- xv6-riscv：提交 `fa2ddcb7ca87a77af579380a6eafd5aff163b44f`，工作树从镜像内 `/opt/xv6` 复制到独立 Docker 卷后重新构建
- 工具版本：QEMU 8.2.2、`riscv64-unknown-elf-gcc` 13.2.0、`gdb-multiarch` 15.1、Python 3.12.3
- QEMU 参数：`-machine virt -bios none -kernel kernel/kernel -m 128M -smp 1 -nographic -global virtio-mmio.force-legacy=false`，挂载 `fs.img`（`virtio-blk-device`），另加 `-s` 打开 gdbstub
- 断点过滤：`break usertrap if cpus[0].proc && cpus[0].proc->pid == 2`，固定单核，只在串口输入 `ls` 唤醒 `sh` 后命中

## 复现方式

在一台装有 Docker 且已拉取 `geek-eda:xv6` 的机器上，于本目录执行：

```bash
./run.sh
python3 verify_results.py --results results/local-1
```

`run.sh` 会建一个临时 Docker 卷，把参考源码复制进去并校验提交，重新构建内核与 `fs.img`；随后驱动 QEMU 串口和 gdb，采集 `run1.log`、`gdbwalk-observations.json`；再用 `handwalk.py` 从原始 PTE 值独立算出手工链，最后由 `verify_results.py` 逐项核对。结果默认写入 `results/local-1/`，想保留随包记录不被覆盖时另设 `RESULTS_DIR=results/repeat-1`。

## 不在本次范围内的东西

- 不改源码：`source-before.sha256` 与 `source-after.sha256` 对 73 个被 git 跟踪的 `kernel/`、`user/`、`mkfs/` 文件和顶层 `Makefile` 逐一哈希，前后一致，`source-status-after.txt`、`source-after.diff` 为空。
- 只做读操作：gdb 的 `set $var` 是调试器侧变量，不写回目标内存。
- 单核 TCG：结果只代表这一轮单核启动，地址由 `kalloc` 分配顺序决定，换一次启动数值会变，印证的是方法与位段关系；多核、ASID 非 0、超级页、非规范地址留待其他实验。

## 本次实测的关键数值（`results/local-1/`）

| 观察项 | 本次值 |
|---|---|
| 内核态 `satp` | `0x8000000000087fff`（`kernel_pagetable=0x87fff000`） |
| `sh` 的 `pagetable` / `sz` / `trapframe` | `0x87f41000` / `0x5000` / `0x87f55000` |
| 按 `MAKE_SATP` 算出的用户 `satp` | `0x8000000000087f41`（MODE=8，ASID=0，PPN=`0x87f41`，根表 PA=`0x87f41000`） |
| `userret` 单步 4 条指令后 gdb 读到的 `satp` | `0x8000000000087f41`，与预期相等 |
| `VA 0x4000`（`sh` 栈） | PTE2 `0x21fcf401` → PTE1 `0x21fcf001` → PTE0 `0x21fce0d7`（`V R W U A D`），PA `0x87f38000` |
| `VA 0x3fffffe000`（TRAPFRAME） | PTE2 `0x21fd0001` → PTE1 `0x21fcfc01` → PTE0 `0x21fd54c7`（`V R W A D`），PA `0x87f55000`，等于 `p->trapframe` |
| `VA 0x0`（`sh` 代码段首页） | PTE2 `0x21fcf401` → PTE1 `0x21fcf001` → PTE0 `0x21fcf85b`（`V R X U A`），PA `0x87f3e000` |

`handwalk.py` 对每一级都打印 `match=yes`，末行为 `HAND_RESULT all_match=yes walks=3`；`verify_results.py` 末行为 `ALL 109 CHECKS PASSED`。

## 文件说明

| 文件 | 作用 |
|---|---|
| `run.sh` | 主机侧入口：环境记录、卷准备、干净构建、会话驱动、源码前后哈希、手工链与校验 |
| `gdb_walk_session.py` | 启动 QEMU 并驱动 `gdb-multiarch`，在 `usertrap` 与 `userret` 取 `satp`，按位段读三级 PTE 并打印 `GDBMARK`/`GDBWALK` 行 |
| `handwalk.py` | 只吃 `gdbwalk-observations.json` 里的原始 64 位值，按 Sv39 位段独立重算 `satp` 字段、三级索引、PTE 各位与最终 PA，与 gdb 逐级对照 |
| `verify_results.py` | 离线核对：提交、镜像、日志首末行、`satp` 公式、三级索引、PTE 标志、三条链与手工链一致性，输出 `verified-summary.json` |
| `results/local-1/run1.log` | 带命令头的完整 gdb 会话（226 行，首行命令，末行 `[gdb exit=0]`） |
| `results/local-1/handwalk.log` | 手工链输出（`HAND ...` 行 + `HAND_RESULT all_match=yes walks=3`） |
| `results/local-1/console.log` | QEMU 串口记录：启动、`init: starting sh`、输入 `ls` 后的根目录列表 |
| `results/local-1/gdbwalk-observations.json` | gdb 会话解析出的 `satp` 与三条 VA 链的原始 PTE 值，供 `handwalk.py` 使用 |
| `results/local-1/environment.log`、`qemu-cmd.txt`、`build-hashes.txt` | 环境、QEMU 命令行、内核与 `fs.img` 哈希 |
| `results/local-1/source-*.txt`、`source-*.sha256`、`source-after.diff` | 源码提交与前后哈希比对，证明内核树在会话前后一致 |
| `results/local-1/verify.log`、`verified-summary.json` | 109 项核对明细与汇总 |
