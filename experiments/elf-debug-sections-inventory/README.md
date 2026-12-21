# ELF 调试节清单实验

**对应教程**：https://geek-doc.cn/concepts/elf/elf-debug-sections-inventory.html（教程上线后生效）

本实验用同一份包含函数、形参、局部变量、宏、循环和多行分支的 C 样本，比较 `-g0`、`-g1`、`-g2`、`-g3` 产生的 DWARF 节，并补充 DWARF 4/5、zlib 压缩、优化后位置与范围列表，以及 `strip`、`objcopy --only-keep-debug`、`.gnu_debuglink` 对照。

## 文件

- `sample.c`：实验源码，所有等级使用同一文件。
- `run.sh`：编译、运行样本，生成完整 `readelf -SW` 与 DWARF 转储。
- `summarize.py`：解析节表，输出字节数 CSV 和汇总，并执行 81 项断言。
- `results/run1.log`：完整运行记录。
- `results/sections.csv`：所有样本的节名、类型、十六进制字段换算后的大小和标志。
- `results/inventory.csv`：各样本文件大小及重点调试节大小。
- `results/sha256.txt`：全部 ELF 样本及分离调试文件的 SHA-256。
- `results/summary.txt`：可读汇总。
- `results/assertions.txt`：逐项断言结果。
- `results/readelf/`：完整节表、`info`、`decodedline`、`macro`、`loc`、`ranges` 输出。

构建产物放在临时的 `.build/` 目录，脚本退出时删除；实验包不保存 ELF 可执行文件、目标文件或核心转储。设置 `KEEP_BUILD=1 bash run.sh` 可保留构建产物供继续检查。

## 依赖与复现

需要 Linux、GCC、GNU Binutils（`ld`、`readelf`、`objcopy`、`strip`）、Python 3、`sha256sum` 和 POSIX shell。

```bash
cd experiments/elf-debug-sections-inventory
bash run.sh
```

本次使用的 Linux x86_64 容器也可以直接复现：

```bash
docker run --rm \
  -v "$PWD":/exp \
  -w /exp \
  geek-eda:ccache \
  bash run.sh
```

脚本会重新生成 `results/run1.log`、CSV 和 DWARF 文本。只重新解析已有结果时，可以运行：

```bash
python3 summarize.py /path/to/build results/readelf results
```

其中第一个参数必须是包含各样本 ELF 文件的目录，因为脚本会同时用 `stat` 核对文件大小。

## 本次实测环境

- 日期：2026-12-21 UTC。
- 系统：Linux x86_64，Ubuntu 24.04 用户态。
- GCC 13.3.0（Ubuntu 13.3.0-6ubuntu2~24.04.1）。
- GNU ld、readelf、strip、objcopy 2.42。
- Python 3.12.3。
- 主矩阵编译参数：`-O0 -Wall -Wextra -fno-pie -no-pie -Wl,--build-id=none`。
- 原始构建目录为 `/exp`。换用其他绝对路径时，DWARF 的 `comp_dir`、`.debug_line_str` 和文件总大小可能小幅变化；请比较同次构建内各样本的关系，不要直接照搬原始字节数。
- 所有程序及 strip 后程序均输出 `debug-inventory result=21`。

主矩阵的字节数如下；`debug_total` 是 `.debug_*` 与 `.zdebug_*` 的 `sh_size` 之和，不等于整个文件大小增量。

| 样本 | 文件大小 | debug_total | `.debug_info` | `.debug_line` | `.debug_str` | `.debug_macro` |
|---|---:|---:|---:|---:|---:|---:|
| g0 | 15880 | 0 | 0 | 0 | 0 | 0 |
| g1 | 16904 | 562 | 107 | 137 | 175 | 0 |
| g2 | 17304 | 959 | 295 | 137 | 238 | 0 |
| g3 | 31656 | 15237 | 299 | 146 | 12040 | 2434 |
| g2-zlib | 17136 | 788 | 208 | 137 | 209 | 0 |

`g2-zlib` 的 `.debug_info`、`.debug_abbrev`、`.debug_str` 带 `C` 标志；表中记录的是当前节表大小。`g1` 的 `decodedline` 已有 22 行匹配 `sample.c` 的地址映射，但 `info` 转储没有 `DW_TAG_variable` 或 `DW_TAG_formal_parameter`；`g2` 能找到这些 DIE 和源码变量名；`g3` 的宏转储包含 `SAMPLE_SCALE`、`SAMPLE_LABEL`、`SAMPLE_ADD`。

`-O2` 的 DWARF 5 样本出现 `.debug_loclists`（54 字节）和 `.debug_rnglists`（23 字节）；对应 DWARF 4 样本出现 `.debug_loc`（104 字节）和 `.debug_ranges`（32 字节）。这些列表不是每个 `-g2` 文件都必然存在。

## 限制

- 节集合、默认 DWARF 版本、宏编码和压缩行为只代表上述工具链与源码，不是所有架构、编译器或链接器的固定清单。
- `-g1`、`-g2`、`-g3` 的精确语义由编译器决定；不要把本样本中“g1 无局部变量 DIE”推广成所有编译器的统一行为。
- 断言按本次 GCC/binutils 输出编写。更换版本后，大小、行表行数和可选节可能变化，应先检查新的完整输出，再调整断言。
- 本实验只验证 ELF 节和 DWARF 静态内容，没有运行 GDB、读取 core 或验证调试器交互；不据此声称某种分离方案一定能恢复特定回溯或变量值。
- `app-g2.debug` 由 `objcopy --only-keep-debug` 生成，只用于保存调试信息，不作为可执行程序运行。GNU readelf 2.42 查看其程序头映射时会对空的 `PT_INTERP` 打印提示，但节表和 DWARF 转储仍可读取。
