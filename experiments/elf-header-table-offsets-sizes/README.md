# ELF 头表偏移与表项尺寸实验

对应教程：https://geek-doc.cn/concepts/elf/elf-header-table-offsets-sizes.html

本目录用同一组 ELF 文件核对 `e_phoff`、`e_shoff`、`e_phentsize`、`e_phnum`、`e_shentsize`、`e_shnum` 与 `e_shstrndx`。Python 解析器只读取文件，按 ELF32/ELF64 的真实头布局计算：

```text
程序头表范围 = [e_phoff, e_phoff + e_phentsize × 解析后的 e_phnum)
节头表范围   = [e_shoff, e_shoff + e_shentsize × 解析后的 e_shnum)
```

## 文件

- `hello.c`：编译成默认 PIE 可执行文件和 ELF32 可重定位目标。
- `elf_tables.py`：解析 Ehdr、程序头和节头，计算表范围，并沿 `e_shstrndx` 找到节名字符串表。
- `verify_readelf.py`：把解析出的原始头字段与 `readelf -hW` 对照，并统计 `readelf -lW`、`readelf -SW` 的表项行数。
- `gen_extended_elf.py`：生成位于扩展编号边界的静态分析样本。
- `xxd_check.py`：调用真实 `xxd` 转储偏移字段、0 号表项、`.shstrtab` 和 `.text` 名字字符串。
- `results/`：本次运行日志、头部文本与解析器 JSON 结果，不含 ELF 二进制。

## 复现

需要 Linux、GCC、GNU Binutils（含 `readelf`）、`xxd`、Python 3；`hello32.o` 使用 `gcc -m32 -c`，只需生成 32 位目标，不链接 32 位程序。Ubuntu 上若编译器不支持该选项，可安装 `gcc-multilib`；`xxd` 通常由 `xxd` 软件包提供。

```bash
cd experiments/elf-header-table-offsets-sizes
KEEP_BUILD=1 bash run.sh
python3 xxd_check.py
```

也可以使用包含 GCC 13.3.0 与 GNU readelf 2.42 的容器：

```bash
docker run --rm \
  -e KEEP_BUILD=1 \
  -v "$PWD":/exp \
  -w /exp \
  geek-eda:ccache \
  bash run.sh
python3 xxd_check.py
```

`run.sh` 会把 `/bin/true` 复制到临时构建目录用于静态分析。`KEEP_BUILD=1` 保留 `build/`，供 `xxd_check.py` 继续读取；确认不再需要后删除该目录即可。二进制和 `build/` 不应提交。

## 本次样本的关键结果

| 样本 | 类别 | 程序头表 | 节头表 | e_shstrndx |
|---|---|---|---|---|
| `hello-pie` | ELF64 / PIE | 偏移 64，56 × 13，结束于 792 | 偏移 13992，64 × 29，结束于 15848 | 28 |
| `hello32.o` | ELF32 / REL | 无程序头 | 偏移 696，40 × 14，结束于 1256 | 13 |
| `true.system` | ELF64 / 系统 PIE | 偏移 64，56 × 13，结束于 792 | 偏移 25016，64 × 30，结束于 26936 | 29 |
| `extended-numbering.elf` | ELF64 / 构造样本 | `PN_XNUM`，实际 65535 | `e_shnum=0`，实际 65281 | `SHN_XINDEX`，实际 65280 |

`hello-pie` 的 `.shstrtab` 位于文件偏移 13717、长度 268 字节，范围结束于 13985；节头表从 13992 开始，两者之间有 7 字节对齐填充。`e_shstrndx=28` 是节头索引，不是字符串表的文件偏移。

## 扩展编号样本的边界

`gen_extended_elf.py` 生成一个约 7.85 MB 的 ELF64 文件，包含 65535 个 `PT_NULL` 程序头和 65281 个主要为 `SHT_NULL` 的节头，最后一个节是 `.shstrtab`。它只用于观察头部扩展字段与范围计算，不是可运行程序，也不代表真实大型项目的链接产物，切勿执行。

扩展字段的含义依据 System V gABI 的 ELF header、section header 章节，以及 GNU/Linux `/usr/include/elf.h` 中 `PN_XNUM` 的注释：

- `e_shnum=0` 且存在节表时，实际节数在 0 号节头的 `sh_size`。
- `e_shstrndx=0xffff`（`SHN_XINDEX`）时，实际索引在 0 号节头的 `sh_link`。
- `e_phnum=0xffff`（`PN_XNUM`）时，实际程序头数在 0 号节头的 `sh_info`。

对这个构造样本，`readelf -hW` 已显示 `65535 (65535)`、`0 (65281)`、`65535 (65280)` 三组原值与解析值。完整逐行枚举六万余个空表项会让 `readelf -lW` 的后续映射扫描耗时很长，因此交叉检查脚本对超过 1024 项的构造样本跳过整表行数枚举；普通样本仍逐行核对。

参考资料：

- [System V gABI: ELF Header](https://www.sco.com/developers/gabi/latest/ch4.eheader.html)
- [System V gABI: Section Header](https://www.sco.com/developers/gabi/latest/ch4.sheader.html)
