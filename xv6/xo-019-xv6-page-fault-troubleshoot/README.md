# xv6 缺页异常排查实验

对应教程：https://geek-doc.cn/xv6/expert/xv6-page-fault-troubleshoot.html

## 要回答的问题

同样是用户态地址翻译失败，为什么有的直接打 `usertrap(): unexpected scause` 并杀掉进程，有的被 `vmfault()` 悄悄补一张零页，还有的根本不进 `usertrap()`、只让 `read()` 或 `write()` 返回 -1？

实验在固定提交的 xv6-riscv 上跑九个独立子场景，覆盖三类真实故障来源：

- **A. 直接访问内核页或高地址**：读、写 `TRAPFRAME`（`0x3FFFFFE000`），对照懒分配的堆页与刚越过 `p->sz` 的页面；
- **B. 栈溢出踩 guard page**：`exec()` 在用户栈下方留的 `PTE_U=0`、`PTE_V=1` 页，用真实递归把栈压下去；
- **C. 把非法用户指针交给系统调用**：`read()` / `write()` 分别传懒堆页和 `TRAPFRAME`，观察 `copyin()` / `copyout()` 里 `walkaddr()` 与 `vmfault()` 的配合。

补丁只在 `vmfault()` 中加了两行打印，把 `va`、`psz`、`read`、`ismapped()` 和返回值直接写进串口日志，方便把硬件异常码与内核分支一一对上；原有分流逻辑一行未改。

## 固定环境

- xv6-riscv：`fa2ddcb7ca87a77af579380a6eafd5aff163b44f`
- Docker 镜像：`geek-eda:xv6`
- 镜像 ID：`sha256:2dd97e02e93d44e8f4e877671b38523c827bc2544dade2564ddb40561ece521c`
- QEMU 8.2.2，`riscv64-unknown-elf-gcc` 13.2.0
- QEMU `virt`、128 MiB RAM、1 个 CPU、`-nographic`
- 宿主机只需要 Bash、Docker 和 Python 3；校验脚本只使用 Python 标准库

`run.sh` 会核对镜像 ID 与源码提交，把 `/opt/xv6` 复制到独立 Docker volume 中打补丁、构建并运行，结束后删除容器与工作卷；不会改写镜像里的参考源码，也不会改写宿主机上的 xv6 工作树。

## 复现

在公开仓库的 `xv6/xo-019-xv6-page-fault-troubleshoot/` 目录执行：

```bash
./run.sh
python3 verify_results.py --results results/local-1
```

默认结果写入 `results/local-1`。目标结果已存在时脚本会停止；确认重跑同一目录时显式设置 `OVERWRITE=1`，旧的顶层结果文件会先归档到 `attempts/<时间戳>-<进程号>/`。需要保留工作卷以便检查时设置 `KEEP_VOLUME=1`，也可用 `RESULTS_DIR` 指定新目录。

## 校验口径

`verify_results.py` 不搜索成功关键字。它按 `kernel/trap.c`、`kernel/vm.c` 与 `copyin()` / `copyout()` 的分支关系独立重算每个场景的期望值，再逐段核对：

- 场景顺序与 `XO019 BEGIN` / `XO019 PARENT` 配对，父进程 `wait` 状态（正常结束为 0，被杀为 -1）；
- 目标虚拟地址按 4096 字节对齐，且对 `TRAPFRAME`、懒堆页、`sz` 之上页面、guard page 各自套用对应判据；
- 每次 `XO019_VMFAULT` 的 `va`、`psz`、`read`、`ismapped()` 与紧随其后的 `XO019_VMFAULT_RESULT` 是否与源码分支一致：`va >= psz` 或 `ismapped()==1` 时返回 0，否则返回 128 MiB 物理内存范围内的非零页地址；
- 预期被杀的场景是否恰好有一条 `usertrap(): unexpected scause`，且 scause 为 `0xd`（load）或 `0xf`（store）、`pid` 与子进程一致、`stval` 等于目标虚拟地址或落在 guard page 区间内；
- 系统调用场景是否没有 `usertrap()` 报错，且 `read()` / `write()` 返回值（8 或 -1）和懒堆页读回内容（`0x0` 或 README 前 8 字节 `0x6120736920367678`）与补页/拒绝分支相符；
- 全篇 `unexpected scause` 为 4 条、`XO019_VMFAULT` 为 9 条，且没有内核 panic。

结果写入 `parsed-results.json` 与 `verified-summary.json`。

## 结果文件

- `environment.log`：UTC 日期、系统与 Docker 版本、镜像 ID、工具版本与固定配置
- `source-commit.txt`、`source-before.sha256`：源码提交与打补丁前的文件哈希
- `xv6-pfault-diag.patch`：补丁全文；`applied.diff`：容器内对已跟踪文件的实际改动
- `build.log`、`build-hashes.txt`：构建输出与内核、文件系统镜像哈希
- `run1.log`、`run1.raw.log`、`run1.json`：完整串口文本、原始字节流与会话计时
- `parsed-results.json`、`verified-summary.json`：逐场景解析结果与校验结论

## 补丁与手工检查

`xv6-pfault-diag.patch` 修改：

- `Makefile`：`UPROGS` 中加入 `_pfaulttest`
- `kernel/vm.c`：在 `vmfault()` 入口打印 `XO019_VMFAULT`，在返回前打印 `XO019_VMFAULT_RESULT`；分流条件与补页动作保持原样
- `user/pfaulttest.c`：九个独立子进程的测试程序（本目录 `user/` 下另存一份源码副本）

在固定提交上可手工应用：

```bash
git apply --check /path/to/xv6-pfault-diag.patch
git apply /path/to/xv6-pfault-diag.patch
make clean && make -j2 && make fs.img && make qemu CPUS=1
```

进入 shell 后运行 `pfaulttest`。结束后用 `git restore .` 并删掉未跟踪的 `user/pfaulttest.c` 即可恢复；自动化脚本全程使用独立副本，不需要手工恢复。

## 实验边界

实验只跑单 CPU、用户态 load/store、`read()`/`write()` 和真实用户栈溢出；`vmfault()` 里的两行打印属于观测手段，用于暴露分支判定，不改变内核原有决策。它验证的是这份 xv6 版本 `usertrap()`、`vmfault()` 与 `copyin()` / `copyout()` 的分流行为，不代表真实硬件 MMU 在所有异常码、取指 fault、多核 TLB 一致性或超级页场景下的全部行为。
