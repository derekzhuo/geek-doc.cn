# readelf -x -p -R 实验：原始字节、字符串与重定位后内容

对应教程：https://geek-doc.cn/concepts/elf/readelf-hex-string-dump-options.html（上线后生效）

本实验编译一个未 strip 的 x86-64 PIE 和一个可重定位目标文件，比较 `readelf -x`、`-p`、`-R` 的选择器、地址列、字符串偏移和重定位行为。Python 辅助脚本直接读取 ELF64 节头，把转储字节与 `sh_offset`/`sh_size` 对应的文件范围逐项比对，并解析 `.dynsym`、`.dynstr` 和 RELA 表。

## 文件

- `dump-sample.c`：包含已知 ASCII 标记、短字符串、含控制字节的字节数组、初始化变量和两个带指针重定位的全局对象。
- `inspect_dumps.py`：只读解析普通 ELF64 小端文件，校验 `-x` 字节与坐标、`-p` 偏移、按编号选择、`.dynsym` 的 `st_name`、RELA 加数以及 `-R` 的实际变化。
- `run.sh`：在临时目录构建并运行样本，保存完整 readelf 输出和断言结果；退出时删除二进制与目标文件。
- `results/run1.log`：2026-12-21 UTC 的完整运行记录。

## 复现

需要 Linux、GCC、GNU Binutils、Python 3、coreutils 和 sha256sum。脚本按 x86-64 System V ABI 编写，其他架构不能直接套用其中的 `R_X86_64_64`、`R_X86_64_PC32` 和 `R_X86_64_PLT32` 断言。

```bash
cd experiments/readelf-hex-string-dump-options
bash run.sh
```

使用本次验证过的工具链容器：

```bash
docker run --rm \
  -v "$PWD":/exp \
  -w /exp \
  geek-eda:ccache \
  bash run.sh
```

只想分析自己的 ELF64 小端文件时，可以单独使用解析器，但它要求传入与样本结构相近、包含所需节的 PIE 和 `.o` 两个文件：

```bash
python3 inspect_dumps.py /path/to/program /path/to/object.o
```

## 本次环境与样本

- Linux x86_64，Ubuntu 24.04 用户态。
- gcc 13.3.0，GNU readelf/ld 2.42，Python 3.12.3。
- PIE 编译参数：`-O0 -Wall -Wextra -fPIE -pie -Wl,--build-id=0x454c462d44554d502d3031342d52454144454c46`。
- 目标文件编译参数：`-O0 -Wall -Wextra -fPIE -c`。
- 程序输出：`ELF-DUMP-RODATA-014 value=42 text=-DUMP-RODATA-014`，退出码 0。`text=` 少了 `ELF` 三个字符，是因为指针指向 `ro_message + 3`。
- PIE：16288 字节，SHA-256 `58076acd77098c4ce6e5fe5a7f353f4c4822da10ba50c6a9bec2c058e53d6ddc`。
- 目标文件：2328 字节，SHA-256 `9a572778e98eba74030e07afcd29eae3eee95ce8a3ce23a7ecc4e4ee196417d8`。

固定 build-id 是一段 20 字节的 ASCII 标记，便于观察 `.note.gnu.build-id`；它不代表普通程序必须使用这种 build-id。源码、编译器或链接器变化后，文件哈希、节编号和地址都可能变化，应重新读取 `readelf -SW`。

## 本次节表坐标

| 节 | 编号 | Type | sh_addr | sh_offset | sh_size |
|---|---:|---|---:|---:|---:|
| `.note.gnu.build-id` | 3 | NOTE | 0x368 | 0x368 | 0x24 |
| `.dynstr` | 7 | STRTAB | 0x480 | 0x480 | 0x8f |
| `.rodata` | 18 | PROGBITS | 0x2000 | 0x2000 | 0x46 |
| `.data.rel.ro` | 23 | PROGBITS | 0x3dc0 | 0x2dc0 | 0x8 |
| `.data` | 26 | PROGBITS | 0x4000 | 0x3000 | 0x20 |
| `.bss` | 27 | NOBITS | 0x4020 | 0x3020 | 0x8 |
| `.comment` | 28 | PROGBITS | 0x0 | 0x3020 | 0x2d |

`-x`/`-R` 首列从 `sh_addr` 开始；`-p` 方括号中的偏移相对节内容起点。比如 `.data` 的 `sh_addr=0x4000`、`sh_offset=0x3000`，而 `.comment` 的 `sh_addr=0`、`sh_offset=0x3020`，三者不能混用。

## 关键实测结论

- `-x` 显示文件中的原始节字节；通过 `sh_info` 关联到目标节的重定位可能触发 NOT applied NOTE，并非所有动态重定位都会提示。
- `-p` 扫描可打印字符序列，不理解 `.dynstr` 的符号索引，也不理解 NOTE 的字段结构；其偏移是节内偏移。
- 在本次 GNU readelf 2.42 的 PIE 上，`.data` 与 `.data.rel.ro` 虽然有 `.rela.dyn` 的 `R_X86_64_RELATIVE`，`-R` 输出仍与 `-x` 相同，不能把它当成运行时重定位后的内存镜像。
- 在可重定位目标文件中，`-R .data.rel.ro.local` 把指针从 0 改为 `S+A=3`；`-R .text` 应用了可支持的 PC 相对重定位，但对 `R_X86_64_PLT32`（类型 4）给出 `unsupported reloc type 4` 警告，退出码仍为 0。
- 本次缺少节名的警告退出码为 0，越界数字编号 999 的退出码为 1；这些状态不应跨 Binutils 版本视为稳定接口，脚本只记录并接受两种非成功状态。
- `-x all` 被当作字面节名，不是“转储全部节”的开关；`.bss` 是 `NOBITS`，只报告没有数据可转储。

最终运行记录包含 `ALL_ASSERTIONS_PASSED=65`。其中“PIE 的 `-R` 与 `-x` 相同”两条断言按 GNU readelf 2.42 校准；换用其他版本时脚本会记录实际是否变化，而不会把该版本差异判成字节解析错误。
