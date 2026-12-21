# ELF 节类型与 A/W/X 标志实验

对应教程：https://geek-doc.cn/concepts/elf/elf-section-types-flags.html（上线后生效）

本实验构建一个未 strip 的 x86-64 普通 PIE，样本包含可执行函数、只读常量、已初始化全局数据和 256 KiB 未初始化数组。实验完整保存 `readelf -SW`、`readelf -lW`、`readelf -dW` 与 `size` 输出，并保存选定符号、指定函数和节的 `nm`/`objdump` 筛选片段；Python 标准库解析器负责核对类型、标志、文件字节、LOAD 归属及 `size` 的汇总数值。

## 文件

- `section-types-flags.c`：实验源码。
- `inspect_sections.py`：只读解析 ELF64 小端文件，检查重点节和 PT_LOAD、PT_GNU_RELRO 的关系，并调用 GNU `size` 对账。
- `run.sh`：在临时目录构建并运行样本，记录工具版本、程序输出、文件大小、SHA-256 和完整检查结果。
- `results/run1.log`：2026-12-21 UTC 的完整运行记录。

构建和运行都在临时目录进行，结束后删除；实验包不保存编译出的 ELF、目标文件或其他二进制产物。

## 复现

需要 Linux、GCC、GNU Binutils、Python 3、`sha256sum` 和支持 `stat -c` 的 coreutils。

```bash
cd experiments/elf-section-types-flags
bash run.sh
```

本次记录来自 Linux x86_64 容器中的 Ubuntu 24.04 用户态；外部读者直接在本机 Linux 环境安装上述工具即可，不依赖特定容器镜像。脚本会重新生成 `results/run1.log`。单独解析已有 ELF64 小端样本时，可以运行：

```bash
python3 inspect_sections.py /path/to/elf64-little-endian-file
```

解析器围绕本样本的普通 ELF64 布局编写，要求存在 `.text`、`.rodata`、`.data`、`.bss`、`.comment`、`.symtab`、`.strtab`、`.dynstr`、`.rela.dyn` 和 `.dynamic`，不支持扩展节编号、ELF32、大端或所有架构的特殊节。分析其他文件时，应以 GNU readelf、目标 ABI 和实际程序头为准。

## 本次构建与结果

- Linux x86_64，Ubuntu 24.04 用户态。
- gcc 13.3.0，GNU readelf/size/objdump/ld 2.42，Python 3.12.3。
- 编译参数：`gcc -O0 -Wall -Wextra section-types-flags.c -o section-types-flags`。
- 程序输出：`value=42 bss0=42 bsslast=43 constant=454c465345435431`，退出码 0。
- 文件大小：16128 字节。
- SHA-256：`8cf921084ae596ece8014f997ae00b118501006f2d9d87c777f1ff1953b1c729`。
- `size`：text 1561、data 604、bss 262176、dec 264341、hex 40895。
- `size -A`：Total 264386，等于上述 dec 加 `.comment` 的 45 字节。该命令只列出 GNU size 纳入 SysV 统计的节，本例为全部带 `SHF_ALLOC` 的节和 `.comment`，不包含 `.symtab`、`.strtab`、`.shstrtab`，因此 Total 不是所有节 `sh_size` 的总和。

重点节的真实字段如下，地址、偏移和大小均为十六进制：

| 节 | Type | Flg | Address | Off | Size | 文件内容 |
|---|---|---|---:|---:|---:|---|
| `.text` | PROGBITS | AX | 0x1060 | 0x1060 | 0x16e | 有，366 字节 |
| `.rodata` | PROGBITS | A | 0x2000 | 0x2000 | 0x3a | 有，58 字节 |
| `.data` | PROGBITS | WA | 0x4000 | 0x3000 | 0x14 | 有，20 字节 |
| `.bss` | NOBITS | WA | 0x4020 | 0x3014 | 0x40020 | 无，Size 是占位大小 |
| `.comment` | PROGBITS | MS | 0x0 | 0x3014 | 0x2d | 有，不分配 |
| `.symtab` | SYMTAB | 无 | 0x0 | 0x3048 | 0x3c0 | 有，不分配 |
| `.strtab` | STRTAB | 无 | 0x0 | 0x3408 | 0x21c | 有，不分配 |
| `.dynstr` | STRTAB | A | 0x480 | 0x480 | 0x8f | 有，动态链接使用 |
| `.rela.dyn` | RELA | A | 0x550 | 0x550 | 0xc0 | 有，动态链接使用 |
| `.dynamic` | DYNAMIC | WA | 0x3dc8 | 0x2dc8 | 0x1f0 | 有，动态链接使用 |

`large_bss` 符号的地址为 `0x4040`、大小为 `0x40000`；`initialized_data` 位于 `0x4010`、大小为 4；`ro_constant` 位于 `0x2008`、大小为 8；`increment` 位于 `0x1149`、大小为 `0x13`。这些地址属于 PIE 的链接虚拟地址，运行时还需结合模块加载基址。

本次 RW LOAD 的 `VirtAddr=0x3db8`、`FileSiz=0x25c`，文件支持的虚拟地址范围结束于 `0x3db8+0x25c=0x4014`；`.bss` 的 `sh_addr=0x4020`，两者之间有 `0xc` 字节的虚拟地址空隙。`.bss` 的 `sh_offset=0x3014` 属于文件偏移坐标系，不能与这里的虚拟地址直接相加。该段 `MemSiz=0x40288`，`MemSiz-FileSiz=0x4002c`，在本例中由上述 `0xc` 空隙和 `.bss` 的 `0x40020` 共同构成，因此不能把整个差值都称为 `.bss`。

上述编号、地址、大小和哈希只属于本次构建。改变源码、编译器、链接选项或架构后，应重新读取当前文件，不要把这些数值当成固定常量。
