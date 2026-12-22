# xv6 页表标志位与缺页异常实验

对应教程：https://geek-doc.cn/xv6/intermediate/xv6-pte-flags-experiment.html

## 要回答的问题

在一张已经映射好的用户页上分别清除 PTE_U、PTE_W、PTE_V 位，再让用户态执行 load 或 store，硬件会报什么异常？为什么清 PTE_V 之后内核静默补了一张零页并让访问成功，而清 PTE_U 或 PTE_W 之后内核直接打印 `usertrap(): unexpected scause` 并杀掉进程？

实验用一个临时系统调用 `pteflag(va, op)` 修改当前进程页表中指定页的单个标志位，再用 `user/pteflagtest.c` 依次 fork 五个子进程跑五个场景，父进程 `wait` 汇总每个子进程的退出状态，使一次 QEMU 会话跑完全部场景。

## 固定环境

- xv6-riscv：`fa2ddcb7ca87a77af579380a6eafd5aff163b44f`
- Docker 镜像：`geek-eda:xv6`
- 镜像 ID：`sha256:2dd97e02e93d44e8f4e877671b38523c827bc2544dade2564ddb40561ece521c`
- QEMU 8.2.2，`riscv64-unknown-elf-gcc` 13.2.0
- QEMU `virt`、128 MiB RAM、1 个 CPU、`-nographic`
- 宿主机只需要 Bash、Docker 和 Python 3；校验脚本只使用 Python 标准库

`run.sh` 会核对镜像 ID 与源码提交，把 `/opt/xv6` 复制到独立 Docker volume 中打补丁、构建并运行，结束后删除容器与工作卷；不会改写镜像里的参考源码，也不会改写宿主机上的 xv6 工作树。

## 复现

在公开仓库的 `xv6/xo-018-xv6-pte-flags-experiment/` 目录执行：

```bash
./run.sh
python3 verify_results.py --results results/local-1
```

默认结果写入 `results/local-1`。目标结果已存在时脚本会停止；确认重跑同一目录时显式设置 `OVERWRITE=1`，旧的顶层结果文件会先归档到 `attempts/<时间戳>-<进程号>/`。需要保留工作卷以便检查时设置 `KEEP_VOLUME=1`，也可用 `RESULTS_DIR` 指定新目录。

## 校验口径

`verify_results.py` 不是搜索 PASS 字样。它按 `kernel/trap.c` 与 `kernel/vm.c` 的分支关系重算每个场景的期望值，再逐段核对：

- 场景顺序与 `XO018 BEGIN` / `XO018 PARENT` 配对，父进程 `wait` 状态（正常结束为 0，被杀为 -1）；
- 基线写入的魔法值 `0x5A5A5A5A5A5A5A5A`、目标虚拟地址按 4096 字节对齐；
- `clear` 的 op 与返回码；
- 预期异常场景是否恰好出现一条 `usertrap(): unexpected scause`，且 scause 为 `0xd`（load）或 `0xf`（store）、pid 与子进程一致、`stval` 等于目标虚拟地址、没有 `STEP=access` 输出；
- 无异常场景是否没有 `unexpected scause` 行，且 `clear-V-load` 读到 `0x0`，证明补上的是零页；
- 全篇 `unexpected scause` 的 scause 多重集为 `[0xd, 0xf, 0xf]`，且没有内核 panic。

结果写入 `parsed-results.json` 与 `verified-summary.json`。

## 结果文件

- `environment.log`：UTC 日期、系统与 Docker 版本、镜像 ID、工具版本与固定配置
- `source-commit.txt`、`source-before.sha256`：源码提交与补丁前的文件哈希
- `xv6-pteflag.patch`：补丁全文；`applied.diff`：容器内的实际生效改动
- `build.log`、`build-hashes.txt`：构建输出与内核、文件系统镜像哈希
- `run1.log`、`run1.raw.log`、`run1.json`：完整串口文本、原始字节流与会话计时
- `parsed-results.json`、`verified-summary.json`：逐场景解析结果与校验结论

## 补丁与手工检查

`xv6-pteflag.patch` 修改：

- `kernel/syscall.h`、`kernel/syscall.c`：新增系统调用号 23 与分派表项
- `kernel/sysfile.c`：实现 `sys_pteflag`，用 `walk(p->pagetable, va, 0)` 取叶子页表项（Page Table Entry，PTE），清一位后执行 `sfence_vma()`
- `kernel/defs.h`、`user/user.h`、`user/usys.pl`：声明、用户原型与陷入桩生成规则（构建时自动生成 `user/usys.S`）
- `Makefile`：`UPROGS` 中加入 `_pteflagtest`
- `user/pteflagtest.c`：五个独立子进程的测试程序（本目录 `user/` 下另存一份源码副本）

在固定提交上可手工应用：

```bash
git apply --check /path/to/xv6-pteflag.patch
git apply /path/to/xv6-pteflag.patch
make clean && make -j2 && make fs.img && make qemu CPUS=1
```

进入 shell 后运行 `pteflagtest`。结束后用 `git restore .` 并删掉未跟踪的 `user/pteflagtest.c` 即可恢复；自动化脚本全程使用独立副本，不需要手工恢复。

## 实验边界

实验只跑单 CPU、用户态访问、且目标页在清位前已建立完整三级页表映射。它验证的是这份 xv6 版本 `usertrap()` 与 `vmfault()` 的分流行为，不代表真实硬件 MMU 在所有异常码、取指 fault、多核 TLB 一致性或超级页场景下的全部行为。`sfence_vma()` 是修改页表项后的必要同步动作；如果省略它，某些实现下可能命中旧 TLB 项而看不到预期异常。
