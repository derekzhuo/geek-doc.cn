# readelf 静态库成员与归档结构实验

**对应教程**：https://geek-doc.cn/concepts/elf/readelf-archive-members-sections.html（教程上线后生效）

本目录用两个最小 C 目标文件构造 GNU ar 归档，观察 `readelf` 如何逐个处理成员，并核对 ar 成员头、归档索引与成员内部 ELF 节头的关系。实验只编译、归档、提取和静态读取目标文件，不执行其中的代码。

## 依赖

- Linux x86-64；其他架构也可尝试，但节数量、偏移和哈希可能不同。
- GCC 与 GNU Binutils，包含 `readelf`、`ar`；本次验证版本为 GCC 13.3.0、GNU readelf/ar 2.42。
- Python 3，仅使用标准库，用于解析 GNU ar 成员头。
- 支持 `ar xN` 与 `ar rcsT` 的 ar 实现；这些选项和输出不能直接套用到所有 BSD、macOS 或 LLVM 工具链。

## 运行

```bash
cd experiments/readelf-archive-members-sections
bash scripts/run.sh 2>&1 | tee results/run1.log
```

脚本会重新编译样本，并把每条命令及其输出写入 `results/`。编译、归档和重复成员提取都在 `mktemp` 创建的临时目录中进行，默认退出时删除；设置 `KEEP_BUILD=1` 可保留该目录，脚本结束时会打印路径。

## 文件

- `scripts/alpha.c`、`scripts/beta_long_name.c`：两个不同符号集合的最小样本。
- `scripts/inspect_archive.py`：只读解析 GNU ar 的 `!<arch>` 与 `!<thin>` 成员头，显示头偏移、名字字段、大小字段和长名解析结果。
- `scripts/run.sh`：构建普通归档、重复同名成员归档和 thin archive，记录 readelf、ar、cmp、SHA-256 与偏移解析结果。
- `results/`：本次运行的完整日志和分命令记录，不包含 `.o` 或 `.a` 编译产物。

## 本次验证得到的关键事实

普通归档 `libdemo.a` 包含 `alpha.o` 和 `beta-long-name.o`。后者的长度触发 GNU 长名表 `//`，所以它自己的 ar 名字字段是 `/0`，不是完整文件名。

| 项目 | 本次结果 |
|---|---:|
| `alpha.o` 大小 | 1376 字节 |
| `beta-long-name.o` 大小 | 1280 字节 |
| 普通 `libdemo.a` 大小 | 2986 字节 |
| `alpha.o` 的 ar 头偏移 | 210 |
| `alpha.o` 的 ELF 起点 | 270（210 + 60） |
| `alpha.o` 的 `e_shoff` | 544，相对成员 ELF 起点 |
| `alpha.o` 的节头数量 | 13 |
| `beta-long-name.o` 的节头数量 | 12 |

`alpha.o` 的节头表在归档中的绝对起点为 `270 + 544 = 814`，表尾为 `270 + 544 + 13 × 64 = 1646`，正好是下一个成员头的偏移。这个等式只描述本次样本；对齐、尾部数据和其他工具链可能改变布局。

重复归档中两个成员都叫 `same.o`，但大小、节头数和全局符号不同。GNU ar 2.42 的 `ar xN 1 ...` 与 `ar xN 2 ...` 可按序号分别提取；不带 `N` 的普通 `ar x` 在同一目录连续释放同名成员，最后留下的文件与第二个成员相同。

thin archive 的 ar magic 为 `!<thin>`。本次普通归档为 2986 字节，thin archive 为 358 字节；后者仍保存符号索引、长名表和成员头，但不保存两个普通成员的目标文件载荷。移走 `thin-obj/` 后，`readelf -hSW libthin.a` 报告外部成员不可读并以 1 退出，因此 thin archive 不是自包含静态库。

GNU readelf 2.42 不把 `libdemo.a(alpha.o)` 当作成员选择写法，而会尝试打开这个字面文件名并报错。其他版本或其他实现可能提供不同选择器，应以实际工具的帮助和输出为准。完整原始输出见 `results/run1.log`。
