# readelf Section to Segment mapping 实验

**对应教程**：https://geek-doc.cn/concepts/elf/readelf-section-to-segment-mapping.html（教程上线后生效）

这个实验生成一个未 strip、带 DWARF 调试信息的 x86-64 no-pie 可执行文件，对照完整的 `readelf -SW`、`readelf -lW` 与文件中的 ELF64 头表，核对 Section to Segment mapping。

## 文件

- `mapping_demo.c`：包含函数、只读常量、已初始化全局变量和 64 KiB 未初始化数组。
- `run.sh`：编译、运行样本，保存命令输出并调用校验脚本；临时目录在退出时删除。
- `verify_mapping.py`：直接解析 ELF64 节头和程序头，再与 `readelf -lW` 的映射逐行比较，同时断言关键节的归属。
- `results/run1.log`：本次完整输出，包括 `-hW`、`-SW`、`-lW` 和 70 项断言结果。

## 依赖

- Linux x86-64 环境。
- GCC 与 GNU binutils（脚本使用 `gcc`、`readelf`）。
- Python 3，仅使用标准库。
- 可选：通过 `CC`、`READELF`、`PYTHON` 环境变量指定其他可执行文件。

## 复现

在本目录执行：

```bash
./run.sh
```

若要重新生成日志：

```bash
set -o pipefail
./run.sh 2>&1 | tee results/run1.log
```

本次实测环境为 Ubuntu 24.04 容器、x86-64、GCC 13.3.0、GNU readelf 2.42、Python 3.12.3，日期为 2026-12-22。样本使用以下编译参数：

```bash
gcc -g -O0 -Wall -Wextra -fno-pie -no-pie mapping_demo.c -o mapping_demo
```

本次二进制的 SHA-256 记录在 `results/run1.log` 中。编译器、链接器、调试信息中的源码路径或构建目录发生变化时，哈希、节大小和编号都可能变化，应重新读取输出，不要照搬具体地址或下标。

## 校验范围与限制

校验器按“节完整包含于程序头的虚拟地址范围”推导本样本的映射，并要求它与 readelf 2.42 的每一行一致。`.bss` 使用程序头的 `MemSiz` 范围，而不是文件大小。

该脚本只覆盖本实验的 ELF64 小端 x86-64 no-pie 样本，不支持 ELF32、扩展节编号、归档文件或任意被裁剪的 ELF；也没有分析 PIE 运行时加载基址和 `/proc/<pid>/maps`。不同 binutils 或链接脚本对空节、跨界节及 RELRO 布局可能采用不同安排，换环境后应同时检查原始输出，不能把本样本的程序头下标当成固定常量。
