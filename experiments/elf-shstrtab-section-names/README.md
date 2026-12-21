# .shstrtab 与 ELF 节名解析实验

对应教程：https://geek-doc.cn/concepts/elf/elf-shstrtab-section-names.html（上线后生效）

本目录构造一个最小 ELF64 x86-64 可重定位目标文件，用三种方式核对节名：

1. `readelf -hW`、`readelf -SW` 与 `readelf -x .shstrtab`；
2. Python 直接解析 ELF64 头、节头和 `.shstrtab` 字节；
3. 将全部 13 个节的名字、`sh_offset`、`sh_size` 与 readelf 输出逐项比较。

随后在临时副本中修改 `sh_name`、字符串表末尾字节或 `e_shstrndx`，只使用 readelf 静态读取，绝不执行异常副本。

## 文件

- `scripts/section-names.c`：最小样本源码。
- `scripts/elf_names.py`：只读 ELF64 解析器，输出每个节的 `sh_name`、NUL 位置和还原结果。
- `scripts/verify_readelf.py`：比较 Python 解析结果与 `readelf -hW/-SW`。
- `scripts/mutate_elf.py`：生成五类受控副本。
- `scripts/run.sh`：构建、解析、对账并记录全部异常分支。
- `results/`：本次运行日志、readelf 文本、名字解析 JSON 和各副本输出，不含 ELF 二进制。

## 复现

需要 Linux、GCC、GNU Binutils（含 `readelf`）和 Python 3。

```bash
cd experiments/elf-shstrtab-section-names
bash scripts/run.sh
```

也可以使用包含 GCC 13.3.0 与 GNU readelf 2.42 的容器：

```bash
docker run --rm \
  -v "$PWD":/exp \
  -w /exp \
  geek-eda:ccache \
  bash scripts/run.sh
```

默认在退出时删除 `build/`；需要保留样本和异常副本时，设置 `KEEP_BUILD=1`。生成的 `.elf` 异常副本只用于静态分析，请勿执行。

## 本次样本的关键结果

原始 `section-names.o` 为 1520 字节，SHA-256：

```text
92b5a8c6c9c33fa461adc9b2a7a266982dcde8a09ce3608d6e6e0a525862db83
```

头部与字符串表：

- `e_shoff=688`、`e_shentsize=64`、`e_shnum=13`、`e_shstrndx=12`。
- 第 12 个节头是 `.shstrtab`：`sh_offset=576`、`sh_size=108`，文件范围为 `[576,684)`。
- `.text` 的 `sh_name=32`，名字位于文件偏移 608，字节为 `2e 74 65 78 74 00`。
- `.rela.text` 与 `.text` 共享后缀，`.rela.eh_frame` 与 `.eh_frame` 共享终止 NUL。

GNU readelf 2.42 对本次五类修改均给出 `readelf -hW/-SW/-sW` 退出码 0，且 `-SW` 没有额外错误文本：

| 修改 | readelf 的显示 |
|---|---|
| `.text` 的 `sh_name` 从 32 改为 140 | `[1] <corrupt>`，其他节字段仍可读 |
| `.text` 的 `sh_name` 从 32 改为 33 | `[1] text`，指向合法的后缀字符串 |
| `.shstrtab` 最后一个 NUL 改为 `X` | `.eh_frameX`、`.rela.eh_frameX`，无终止符警告 |
| `e_shstrndx` 从 12 改为 10（`.symtab`） | 所有节名为空；符号名仍可经 `.strtab` 读取 |
| `e_shstrndx` 从 12 改为 21（超过 13 个节头） | `-SW` 所有节名显示 `<no-strings>`；`-hW` 行尾标注 `<corrupt: out of range>` |

`.symtab` 案例的全空名是因为本次 13 个 `sh_name` 落点的首字节恰好都是 NUL，不是 `SHT_SYMTAB` 作为节名表时的固定行为。类型不符本身不保证全空；换用其他字节可能显示后缀文本、乱码或 `<corrupt>`。

这些现象只对应上述工具版本和明确的字节修改，不应推广为所有 readelf 实现的行为。完整原始输出见 `results/run1.log`。
