# ELF 文件头截断分诊实验

对应教程：https://geek-doc.cn/concepts/elf/elf-truncated-header-triage.html

本实验回答一个具体问题：同一个 ELF64 PIE 只剩文件开头的 0、8、16、32、64 字节时，`file`、`readelf` 和 `xxd` 分别能看到什么，哪些字段已经可以人工抢救，哪些结构仍完全不在文件中。

这里的“截断到 N 字节”指**保留原文件前 N 字节，最终文件大小为 N**，不是从文件开头删除 N 字节。所有截断都写入新的 `prefix-N.elf` 副本，原始 `sample.elf` 只被读取；脚本在前后比较它的 SHA-256。

## 文件

- `sample.c`：最小 C 程序，编译成默认 PIE。
- `run.sh`：构建样本，生成 0/8/16/32/64 字节副本，逐一记录 `file`、`readelf -hW/-lW/-SW` 的 stdout、stderr 和退出码。
- `inspect_elf.py`：只读解析前缀，报告 Ehdr 是否完整、哪些字段可用，以及普通编号下 PHT/SHT 的声明范围是否越过文件尾。它不处理扩展节编号，也不尝试修复文件。
- `xxd-record.sh`：对同一份 `build/` 样本记录前 128 字节；不足 128 字节时自然只显示现存字节。
- `results/run1.log`：本次完整运行记录与原始字节转储。

## 复现

需要 Linux、GCC、GNU Binutils、`file`、Python 3；`xxd` 可在 Linux 或 macOS 主机运行。不要执行任何截断副本，它们只供静态读取。

```bash
cd experiments/elf-truncated-header-triage
KEEP_BUILD=1 bash run.sh
```

如果运行环境有 `xxd`，`run.sh` 会在末尾自动调用 `xxd-record.sh`。如果提示未找到 `xxd`，可在带 `xxd` 的主机上、且 `build/` 仍保留时追加记录：

```bash
bash xxd-record.sh
```

使用现有容器复现本次工具组合：

```bash
docker run --rm \
  -e KEEP_BUILD=1 \
  -v "$PWD":/exp \
  -w /exp \
  geek-eda:pcie \
  bash run.sh 2>&1 | tee results/run1.log

# 仅当容器内没有 xxd 时，在主机执行：
bash xxd-record.sh >> results/run1.log
```

确认不再需要 `build/` 后可删除该目录。ELF 二进制是可重建的临时产物，不随实验包提交。

## 本次样本

- 原始大小：15880 字节。
- SHA-256：`77a4b8ec69624585f6482c5419f0e0d25e53ab4f94ee799155843513b8097f7d`。
- ELF64、小端、x86-64、DYN/PIE，入口 `0x1080`。
- `e_phoff=64`、`e_phentsize=56`、`e_phnum=13`，PHT 范围为 `[64,792)`。
- `e_shoff=13960`（`0x3688`）、`e_shentsize=64`、`e_shnum=30`，SHT 范围为 `[13960,15880)`。

## 实际结果摘要

| 保留字节数 | `file` | `readelf -h/-l/-S` | 现存信息 |
|---:|---|---|---|
| 0 | `empty`，退出 0 | 三者均为 `Failed to read file's magic number`，退出 1 | 无 ELF 信息 |
| 8 | `ELF 64-bit LSB (SYSV)`，退出 0 | 三者均为 `Failed to read file header`，退出 1 | 魔数、类别、端序等前 8 字节；`e_ident` 尚不完整 |
| 16 | 同上，退出 0 | 同上，退出 1 | 完整 `e_ident`；`e_type` 等后续字段不存在 |
| 32 | `ELF 64-bit LSB shared object, x86-64, version 1 (SYSV)`，退出 0 | 同上，退出 1 | 可直接读取 `e_type`、`e_machine`、`e_version`、`e_entry`；表偏移字段尚未出现 |
| 64 | 同上，退出 0 | `-h` 打印完整头部，但报告程序头和节头越界；`-l` 只有表头；`-S` 只有“30 个节头”的起始行。三者退出码均为 0 | 完整 Ehdr 和表定位字段；PHT、SHT、代码与节内容均不在这份截断文件中 |

64 字节时两条关键错误是：

```text
readelf: Error: Too many program headers - 0xd - the file is not that big
readelf: Error: Reading 1920 bytes extends past end of file for section headers
```

`0xd` 是头部声明的 13 个程序头，不是说 13 这个数量本身超限；`1920 = 64 × 30`，是节头表自身需要的字节数。`readelf -hW`、`-lW`、`-SW` 在该样本上都以 0 退出，说明脚本不能只检查退出码，还必须检查 stderr 与是否真的列出表项。

## 边界

这些结论只来自上述一个 ELF64 x86-64 PIE、五个截断长度和 GNU readelf 2.42 / file 5.45。ELF32 的完整 Ehdr 是 52 字节，字段偏移也不同；其他链接布局、扩展节编号、非前缀损坏以及其他 readelf 版本可能产生不同文本。本实验没有验证“程序头表完整而节头表缺失”的恢复效果，也没有尝试修复、执行或从损坏文件中提取代码。范围检查只证明声明的表区间是否落在当前文件内，不证明每个表项或段内容有效。

## 工具版本与日期

- Linux x86_64 容器：gcc 13.3.0、GNU readelf/binutils 2.42、file 5.45、Python 3.12.3。
- 原始字节复核：xxd 2024-12-07，在主机读取同一批文件。
- 运行日期：2026-12-21（容器 UTC 14:04）。
