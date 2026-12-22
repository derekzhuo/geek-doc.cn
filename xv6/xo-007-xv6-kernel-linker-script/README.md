# xv6 链接脚本：kernel.ld 的段布局与 0x80000000 入口

对应教程：https://geek-doc.cn/xv6/intermediate/xv6-kernel-linker-script.html

## 要回答的问题

`kernel.ld` 里的 `. = 0x80000000;` 和 `ENTRY(_entry)` 到底做了什么？用真实编译出来的 `kernel/kernel` 对照链接脚本，逐段核对 `.text`、`.rodata`、`.data`、`.bss` 的 VMA（Virtual Memory Address，虚拟地址）、LMA（Load Memory Address，加载地址）、大小与对齐，确认 `_entry` 是否真的落在 ELF 入口地址，以及这份 ELF 是不是 QEMU 实际启动的那一份。

实验不修改内核源码，只做只读分析：从固定提交的 `/opt/xv6` 复制到独立 Docker volume，用 `make` 编译内核与文件系统镜像，收集 `objdump -h`、`readelf -h`、`readelf -l`、`nm -n` 与 `kernel.ld` 原文，再启动一次 QEMU `virt` 进入 shell 并执行 `ls`，证明这份 ELF 可运行。

## 固定环境

- xv6-riscv：`fa2ddcb7ca87a77af579380a6eafd5aff163b44f`
- Docker 镜像：`geek-eda:xv6`
- 镜像 ID：`sha256:2dd97e02e93d44e8f4e877671b38523c827bc2544dade2564ddb40561ece521c`
- QEMU 8.2.2，`riscv64-unknown-elf-gcc` 13.2.0，GNU Make 4.3
- QEMU `virt`、`-bios none`、128 MiB RAM、1 个 CPU、`-nographic`
- 宿主机只需要 Bash、Docker 和 Python 3；校验脚本只使用 Python 标准库

`run.sh` 会核对镜像 ID 与源码提交，结束后删除容器与工作卷；不会改写镜像里的参考源码，也不会改写宿主机上的 xv6 工作树。

## 复现

在公开仓库的 `xv6/xo-007-xv6-kernel-linker-script/` 目录执行：

```bash
./run.sh
python3 verify_results.py --results results/local-1
```

默认结果写入 `results/local-1`。目标结果已存在时脚本会停止；确认重跑同一目录时显式设置 `OVERWRITE=1`，旧的顶层结果文件会先归档到 `attempts/<时间戳>-<进程号>/`。需要保留工作卷以便检查时设置 `KEEP_VOLUME=1`，也可用 `RESULTS_DIR` 指定新目录。

## 校验口径

`verify_results.py` 不搜索成功关键字，而是从 `kernel.ld` 解析出 `ENTRY` 符号、`SECTIONS` 输出段顺序和 `. = 0x80000000` 基址，再按相邻段大小与对齐独立重算每个段的期望 VMA/LMA，逐段与 `objdump -h` 比对：

- 首个 `.text` 的 VMA 必须等于脚本基址，且 `VMA == LMA`（脚本没有 `AT()` 覆盖）；
- 其余各段期望 VMA 由前一段的 `VMA + size` 按该段对齐向上取整得出，并与 `objdump -h` 的 VMA/LMA 逐段相等；
- `.text` 有 `CODE/LOAD/READONLY`，`.rodata` 有 `READONLY/LOAD`，`.data` 有 `LOAD`，`.bss` 只有 `ALLOC` 不占文件字节；调试与属性段 VMA/LMA 均为 0；
- `readelf -h` 的 Entry point address 等于 `nm` 中 `_entry` 的地址，等于脚本基址与 `.text` 起始 VMA，并落在 `.text` 范围内；`kernel/entry.o(_entry)` 与 `ENTRY(_entry)` 指向同一个符号；
- `_trampoline + 0x1000 == etext == .text VMA + .text size`，`end == .bss VMA + .bss size`；
- `readelf -l` 的 LOAD 段 `VirtAddr == PhysAddr == 0x80000000`，`FileSiz` 到 `.data` 结束，`MemSiz` 到 `end`；
- QEMU 会话进入 `init: starting sh` 和 shell 提示符、执行 `ls` 且无 panic，确认分析对象就是可运行的内核。

重算结果写入 `parsed-results.json`，结论写入 `verified-summary.json`。

## 结果文件

- `environment.log`：UTC 日期、系统与 Docker 版本、镜像 ID、工具版本与固定配置
- `source-commit.txt`、`source-before.sha256`：源码提交与构建前的文件哈希
- `build.log`、`build-hashes.txt`：构建输出与内核、文件系统镜像哈希
- `kernel.ld`：链接脚本原文副本
- `objdump-sections.txt`：完整 `riscv64-unknown-elf-objdump -h kernel/kernel` 段表（四项核心证据之一）
- `readelf-header.txt`：完整 `riscv64-unknown-elf-readelf -h kernel/kernel` 文件头（核心证据之一）
- `nm-symbols.txt`：完整 `riscv64-unknown-elf-nm -n kernel/kernel` 符号表（核心证据之一）
- `readelf-program-headers.txt`：程序头与段到 LOAD 段的映射（辅助）
- `objdump-entry.txt`：`_entry` 起始处的反汇编（辅助）
- `run1.log`、`run1.raw.log`、`run1.json`：QEMU 启动串口文本、原始字节流与会话计时
- `parsed-results.json`、`verified-summary.json`：解析结果与校验结论
