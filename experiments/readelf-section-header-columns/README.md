# readelf -S 列含义实验：逐列核对 .text、.symtab 与 .rela.plt

对应教程：https://geek-doc.cn/concepts/elf/readelf-section-header-columns.html（文章上线后生效）

本实验构建一个未 strip 的 x86-64 no-pie 动态程序，保存完整的 `readelf -hW`、`-SW`、`-sW`、`-rW` 和 `-lW` 输出，并用 Python 标准库直接解析 ELF64 节头，核对 `Address`、`Off`、`Size`、`ES`、`Lk`、`Inf` 和 `Al`。

## 文件

- `section-columns.c`：包含一个全局变量、一个普通函数、`main` 和一次 `printf` 调用。
- `inspect_sections.py`：只读解析 ELF64 小端样本，输出三个重点节的原始字段，并检查文件范围、符号表链接和重定位链接。
- `run.sh`：构建并运行样本，记录工具版本、退出码、大小、SHA-256 和完整 readelf 输出。
- `results/run1.log`：2026-12-21 UTC 的完整运行记录。

构建在临时目录进行，结束后删除；实验包不保存二进制、目标文件或 core。

## 复现

需要 Linux、GCC、GNU Binutils、Python 3、`sha256sum` 和支持 `stat -c` 的 coreutils。

```bash
cd experiments/readelf-section-header-columns
bash run.sh
```

使用本次工具链容器：

```bash
docker run --rm \
  -v "$PWD":/exp \
  -w /exp \
  geek-eda:ccache \
  bash run.sh
```

脚本会重新生成 `results/run1.log`。分析其他 ELF 文件时，可以单独运行：

```bash
python3 inspect_sections.py /path/to/elf64-little-endian-file
```

该辅助脚本围绕本次 x86-64 样本编写，要求文件含有 `.text`、`.symtab` 和 `.rela.plt`，只支持普通 ELF64 小端文件和未扩展的节头编号，不负责解析所有架构或所有 `SHT_*` 类型；完整字段仍以 GNU readelf 和目标 ABI 文档为准。

## 本次构建

- Linux x86_64，Ubuntu 24.04 用户态。
- gcc 13.3.0，GNU readelf/ld 2.42，Python 3.12.3。
- 编译参数：`-O0 -Wall -Wextra -fno-pie -no-pie -Wl,--build-id=none`。
- 程序输出：`sample_value=41`，退出码 0。
- 文件大小：15872 字节。
- SHA-256：`0998629d10a16ff6bc6ec0ea7936d879da93d8ee40197d31315bc1f848f38704`。

## 三个重点节的真实字段

| 节 | 编号 | Type | Address | Off | Size | ES | Flg | Lk | Inf | Al |
|---|---:|---|---:|---:|---:|---:|---|---:|---:|---:|
| `.text` | 14 | PROGBITS | 0x401050 | 0x1050 | 0x132 | 00 | AX | 0 | 0 | 16 |
| `.symtab` | 27 | SYMTAB | 0x0 | 0x3050 | 0x360 | 18 | 空 | 28 | 18 | 8 |
| `.rela.plt` | 10 | RELA | 0x4004c0 | 0x4c0 | 0x18 | 18 | AI | 5 | 23 | 8 |

readelf 的 `Address`、`Off`、`Size`、`ES` 按十六进制显示，`Lk`、`Inf`、`Al` 按十进制显示。因此 `.symtab` 的 `ES=18` 表示十六进制 `0x18`，即 24 字节；`Lk=28` 和 `Inf=18` 则是十进制编号。

本次 `.symtab` 的 `Lk=28` 指向 `.strtab`，`Inf=18` 是最后一个 `STB_LOCAL` 符号的索引加 1；本例局部符号连续，所以也正好是首个非局部符号下标。符号 17 是局部的 `_GLOBAL_OFFSET_TABLE_`，符号 18 是全局的 `add_one`。`.rela.plt` 的 `Lk=5` 指向 `.dynsym`，`Inf=23` 指向 `.got.plt`，唯一一条重定位的 `r_offset=0x404000`，符号为 `printf`。

这些编号、地址和大小只属于上述构建。改变源码、编译器、链接选项或架构后，应重新读取当前文件的节表，不要把 28、23、18 等编号当成固定常量。
