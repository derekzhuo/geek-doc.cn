# ELF .comment 编译器版本实验

**对应教程**：https://geek-doc.cn/concepts/elf/elf-comment-compiler-provenance.html（教程上线后生效）

这个实验用两个很小的 C 文件观察 ELF `.comment`：比较 GCC 优化级别、调试信息和编译路径，链接 GCC 与 Clang 目标文件，并检查 `strip`、删除 `.comment`、等长改写以及 GNU Build ID 的变化。`verify.py` 对最终结果执行 26 项检查。

## 文件

- `provenance.c`、`main.c`：可运行的最小示例，正常退出状态为 0。
- `run.sh`：Linux 主实验脚本，生成样本、保存只读命令输出并执行断言。
- `clang-build.sh`：生成 Clang 目标文件，重映射 DWARF 编译目录。
- `run-docker.sh`：在 macOS 或没有完整工具链的环境中依次运行 Clang 与 GCC 两个阶段。
- `patch_comment.py`：仅支持小端 ELF64，按节表定位 `.comment`，执行等长 ASCII 替换。
- `verify.py`：使用 Python 标准库解析节、Build ID 和部分 DWARF 属性。
- `results/run1.log`：完整命令与输出；`results/readelf/` 保存节表、字符串转储和 DWARF 摘录。
- `results/build-id.txt`、`results/sha256.txt`：变体的 Build ID 和文件哈希。

## 复现

文中完整结果对应 x86-64 Linux、GCC 13.3.0、GNU Binutils 2.42、Python 3.12 和 Clang 14.0。使用相同版本时，安装这些工具后可以直接运行：

```bash
bash run.sh
```

其他 GCC 版本不能直接照搬补丁参数：`run.sh` 会查找并替换两处 `13.3.0`，需将它和 `verify.py` 中相关预期同步改为样本实际包含、且替换前后等长的版本字符串。没有 Clang 时，GCC 相关检查仍会执行，混合工具链检查跳过。若要复现文章中的 GCC + Clang 混合样本，先编译 Clang 目标文件，再把它传给主脚本：

```bash
mkdir -p .clang-input
clang -fno-pic -fno-pie -O0 -g2 \
  "-fdebug-prefix-map=$PWD=/virtual/clang-build" \
  -c provenance.c -o .clang-input/clang-prebuilt.o
bash run.sh --clang-object "$PWD/.clang-input/clang-prebuilt.o"
```

macOS 上可使用已经存在的本地 Docker 镜像：

```bash
bash run-docker.sh
```

默认镜像为 `openroad/ubuntu22.04:latest` 和 `geek-eda:ccache`，可用 `CLANG_IMAGE`、`GNU_IMAGE` 覆盖。脚本只检查本地镜像，不会主动下载；没有对应镜像时，请在 Linux 上用上述直接运行方式。实验结束后默认删除 `.build/` 和 `.clang-input/`，设置 `KEEP_BUILD=1` 可保留 `.build/` 中的临时 ELF 文件。

## 本次实测环境与边界

实测日期为 2026-12-21（UTC），x86-64 Linux；GCC 13.3.0、GNU ld/readelf 2.42、Python 3.12.3，Clang 14.0.0。不同发行版和工具链生成的字符串、默认编译选项及节布局可能不同，哈希和 Build ID 不应跨环境对照。

`.comment` 是可选、可合并、可删除也可改写的文本线索。`DW_AT_producer` 只在保留相应调试信息时可用；`DW_AT_comp_dir` 可以被路径映射选项改写。Build ID 也不是整个 ELF 文件的 SHA-256。本实验用于解释这些字段的读取方法和证明边界，不提供二进制可信签名或源码版本认证。
