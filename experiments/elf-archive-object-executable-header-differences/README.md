# ELF 归档、目标文件、可执行文件、共享库与 core 头部对照

对应教程：https://geek-doc.cn/concepts/elf/elf-archive-object-executable-header-differences.html

本实验用同一份 `sample.c` 构建可重定位目标文件、静态归档及其成员、PIE 可执行文件和共享库，再让同一个 PIE 因空指针解引用产生真实 core。所有样本都运行 `readelf -hW`，归档另用 `ar t`、`ar x` 和 `cmp` 核对成员，最后输出 `e_type`、`e_entry`、程序头表与节头表字段矩阵。

## 文件

- `sample.c`：提供一个函数、一个全局变量和可触发 SIGSEGV 的 `crash` 参数。
- `run.sh`：构建、归档解包、真实 core 尝试、完整头部读取、SHA-256 与字段汇总。
- `results/run1.log`：2026-12-21 的完整运行记录，含命令、工具版本、stdout/stderr 与 core 生成状态。
- `results/header-summary.tsv`：从完整 `readelf -hW` 输出提取的字段矩阵。

二进制和 core 是可重建的临时产物，不随实验包提交。脚本默认在退出时删除临时构建目录；需要保留时使用 `KEEP_BUILD=1`。core 含进程内存，只应在受控环境生成和分析，不要上传或提交。

## 复现

需要 Linux、GCC、GNU Binutils（`readelf`、`ar`）、`cmp`、`sha256sum`；`file` 可选。本次 `geek-eda:ccache` 镜像没有安装 `file`，脚本会明确记录并跳过该辅助信息，不影响 ELF 头部结果。

```bash
cd experiments/elf-archive-object-executable-header-differences
bash run.sh 2>&1 | tee results/run1.log
```

使用本次容器工具链：

```bash
docker run --rm \
  -v "$PWD":/exp \
  -w /exp \
  geek-eda:ccache \
  bash run.sh 2>&1 | tee results/run1.log
```

core 是否能落在当前目录取决于 `ulimit -c`、`/proc/sys/kernel/core_pattern`、容器权限和 systemd/apport 等宿主配置。脚本会先放开当前 shell 的 core 大小限制并读取 `core_pattern`；若当前目录没有 core 且镜像有 gdb，会再尝试在崩溃停下后用 `gcore` 生成。仍不可得时输出 `CORE_UNAVAILABLE`，不会用构造的 ET_CORE 头冒充真实转储。

## 本次样本与哈希

工具版本：Linux x86_64；gcc 13.3.0；GNU readelf/ar 2.42；glibc 运行环境为 Ubuntu 24.04。构建使用 `-O0 -Wall -Wextra`，PIE 与共享库显式关闭 build-id。运行日期：2026-12-21（容器 UTC 15:10）。

| 样本 | 大小（字节） | SHA-256 |
|---|---:|---|
| `sample.o` | 1584 | `840063775f513e6f35d831221dc7d6df3c267d5d251bd39eebb10dd9dd6a4448` |
| `libsample.a` | 1768 | `a7a276f66385f05ce4853dba8d8535548ec3ea524b26c63e2cba63a871ba19f9` |
| 归档成员 `sample.o` | 1584 | `840063775f513e6f35d831221dc7d6df3c267d5d251bd39eebb10dd9dd6a4448` |
| `sample.pie` | 15784 | `e2a492eb628d664e722da65917c22d636ebe2d4e019b0c75952d422f8c67a21c` |
| `libsample.so` | 15272 | `25fe7681ce248378b253293bd5a728909e561c1efc9123769a7a17a5129bdde8` |
| 真实 `core` | 294912 | `799bd4bf6b06452d4fe67cff7a6039896271a7a8bf961d1bd0c355c4d0c5c8e8` |

core 的哈希和大小会随进程地址空间、线程、映射与转储策略变化，不能作为其他环境的固定期望值。

## 头部结果

| 样本 | `e_type` | `e_entry` | `e_phoff` / `e_phnum` | `e_shoff` / `e_shnum` | `e_shstrndx` |
|---|---|---:|---:|---:|---:|
| `sample.o` | REL | 0x0 | 0 / 0 | 752 / 13 | 12 |
| 归档成员 `sample.o` | REL | 0x0 | 0 / 0 | 752 / 13 | 12 |
| `sample.pie` | DYN（PIE） | 0x1040 | 64 / 13 | 13992 / 28 | 27 |
| `libsample.so` | DYN（共享库） | 0x0 | 64 / 10 | 13608 / 26 | 25 |
| `core` | CORE | 0x0 | 64 / 23 | 0 / 0 | 0 |

有程序头的三个样本均为 `e_phentsize=56`；有节头的四个 ELF 样本（含归档成员）均为 `e_shentsize=64`。归档 `libsample.a` 本身不是一个 ELF 文件，没有唯一的 Ehdr；`readelf -hW libsample.a` 会显示 `File: libsample.a(sample.o)`，随后逐成员打印头部。

## 边界

这些数字来自一个未 strip 的最小 x86-64 程序和 GNU 工具链 2.42。增删函数、启用调试信息、更换编译选项、链接其他库、使用不同链接器或架构，都会改变程序头与节头数量。core 的程序头数量还取决于崩溃时的内存映射和 coredump 过滤策略。`ET_DYN` 本身不能区分 PIE 与共享库，需要结合 `PT_INTERP`、入口、动态标签和符号等信息；`e_shnum=0` 在普通 core 上通常表示没有节头，但处理扩展节编号时仍要按 ELF 规范检查 `PN_XNUM` 等机制。
