# ELF Note、Build ID 与 ABI-tag 实验

**对应教程**：https://geek-doc.cn/concepts/elf/elf-note-build-id-abi-tag.html（教程上线后生效）

本目录用同一份最小 C 程序观察 ELF Note 的编码和用途：

1. 直接解析 `namesz`、`descsz`、`type`、owner、descriptor 与对齐字节；
2. 对照 `readelf -nW`、`readelf -SW`、`readelf -lW` 和十六进制转储；
3. 比较重复构建、单字符变化、`md5`、`sha1`、`uuid`、显式 ID 与 `--build-id=none`；
4. 检查 `/bin/true`、`/bin/ls` 和动态 glibc 中的 `.note.ABI-tag`；
5. 从带符号文件生成调试文件，再 strip 主程序，比较三者的 Build ID 和文件哈希。

## 依赖与运行

需要 Linux、GCC、GNU Binutils（`readelf`、`ld`、`objcopy`、`strip`）、Python 3、GNU coreutils 和 diffutils。`file` 可选；环境没有该命令时，脚本会明确跳过。

```bash
cd experiments/elf-note-build-id-abi-tag
bash scripts/run.sh
```

脚本在 `work/` 生成 ELF 样本，在 `results/build-matrix.tsv` 写入文件大小、SHA-256 和 Build ID，并在 `results/build-id-table.tsv` 保存适合正文展示的 `file/bytes/build_id` 窄表。默认保留 `work/` 以便继续用 readelf 检查；设置 `KEEP_WORK=0` 可在结束时删除。生成的样本只用于静态分析和运行最小示例，不要执行来源不明的替代样本。

脚本会用非零退出码强制检查关键关系：重复构建逐字节一致、变体源码恰好改变一个字节、`app-changed` 的 Build ID 改变、两个显式 ID 相同、调试文件与 strip 后程序保留原 ID，以及 `app-none` 在指定节中查不到 Build ID。`scripts/test_note_walk.py` 另覆盖合法长 owner、`descsz=0` 和截断 header/name/desc，只使用 Python 标准库。

不同检出路径会改变调试信息中的编译目录，进而改变文件大小、SHA-256 和 Build ID。复现时应比较同一次运行内的上述关系，不要强求与 `results/` 或教程中的字面 ID、哈希完全相同；两次 `uuid` 构建本身也会得到不同值。

独立解析器只支持 ELF64 little-endian。它按本篇 GNU/Linux 普通 note 的 4 字节步长遍历记录；其他架构、操作系统或 core 文件可能采用不同的对齐约定，扩展时应先核对目标 ABI、所属节和 `PT_NOTE` 的布局。`--build-id-only` 是窄口径查询：只扫描名为 `.note.gnu.build-id` 的 `SHT_NOTE`，不回退 `PT_NOTE`，也不查询其他名称；节表被裁剪或节名丢失时可能输出 `-`，这不等于已经证明文件没有 Build ID。

## 文件

- `scripts/sample.c`：最小示例程序。
- `scripts/alignment-note.s`：两条私有 note，描述长度分别为 3 和 1 字节，用来显示 descriptor 后的补齐。
- `scripts/note_walk.py`：无第三方依赖的 ELF64 节、程序头和 note 解析器。
- `scripts/test_note_walk.py`：Note 边界回归测试。
- `scripts/run.sh`：完整构建、检查、关系断言和元数据汇总入口。
- `results/run1.log`：一次连续完整运行的原始输出；本次环境没有 `file`，不含其他机器拼接的输出。
- `results/build-matrix.tsv`：该次运行的真实文件大小、SHA-256 和 Build ID。
- `results/build-id-table.tsv`：同一结果的文件、大小和 Build ID 窄表。

## 本次环境与关键结果

本轮运行环境为 Linux x86_64、Ubuntu 24.04.5、GCC 13.3.0、GNU ld/readelf/objcopy 2.42、Python 3.12.3；容器 UTC 日期为 2026-12-21，实验目录在容器内为 `/experiment`。本次未安装 `file`，因此没有 `file` 输出。

- `app-rep1` 与 `app-rep2` 源码路径、编译参数相同，两个文件逐字节一致，Build ID 都是 `65acb0e34b9d4ea6f32353323fb42e8823843eca`。
- 只把同一路径源文件中的 `A` 改成 `B`，生成文件的 Build ID 变为 `5da3cbcdb5f274906c4776e69e7bf29abe6e5ee3`。
- 默认样式与显式 `sha1` 在该环境中得到相同结果；`md5` 和 `uuid` 的描述长度为 16 字节，`sha1` 为 20 字节。
- 两次 `uuid` 构建得到不同 ID，不能把该样式理解成相同输入的确定性内容摘要。
- 两个不同内容的程序可以通过 `--build-id=0x...` 写成同一个显式 ID。Build ID 是匹配标识，不是源码证明、真实性签名或绝对唯一性保证。
- `--build-id=none` 只去掉 Build ID，`.note.ABI-tag` 和 `.note.gnu.property` 仍可存在。
- 原始文件、`app-rep1.debug` 和 strip 后并添加 `.gnu_debuglink` 的主程序具有相同 Build ID，但三者的 SHA-256 不同。
- 本次检查的 `/bin/true`、`/bin/ls` 和 `/lib/x86_64-linux-gnu/libc.so.6` 都有 Linux 3.2.0 的 ABI-tag，`EI_ABIVERSION` 都是 0；前两者的 `EI_OSABI` 为 System V，libc 为 GNU。其他目标文件或架构可以没有这条 note。

本次只用 GDB 的 `file` 与 `info files` 查看主程序的节映射，没有专门验证 Build ID 缓存自动加载或 core 调试。按 GDB 的 separate debug files 约定，上述 ID 对应的 build-id 缓存路径是 `/usr/lib/debug/.build-id/65/acb0e34b9d4ea6f32353323fb42e8823843eca.debug`；实际搜索目录和 debuginfod 配置以本机 GDB 为准。
