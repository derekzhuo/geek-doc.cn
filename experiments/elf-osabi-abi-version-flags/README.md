# elf-osabi-abi-version-flags 实验包

**对应教程**：https://geek-doc.cn/concepts/elf/elf-osabi-abi-version-flags.html

配合教程《ELF OSABI 与 ABI 版本：EI_ABIVERSION、e_flags 和 GNU ABI-tag 分工》，对照 ELF 头中的 `EI_OSABI`、`EI_ABIVERSION`、`e_flags`，以及 `.note.ABI-tag` 中的 GNU ABI 版本描述。

## 内容

- `run-x86.sh`：在 `geek-eda:ccache` 中用 gcc 13.3.0 构建默认 PIE、`-no-pie`、`-static`、`-static-pie`、普通目标文件、ELF32 目标文件和共享库，并检查 `/bin/ls`、`/bin/true`。输出 `readelf -hW`、`readelf -nW`、`.note.ABI-tag` 原始字节和符号版本需求。
- `run-riscv.sh`：在 `geek-eda:xv6` 中用 `riscv64-unknown-elf-gcc` 13.2.0 构建 RV64GC/软浮点、RV64GC/双精度浮点、RV64IMAC/软浮点目标文件和一个 `-nostdlib` 链接样本，对照 `e_flags` 与 `readelf -A` 的 RISC-V 架构属性。
- `inspect_elf.py`：直接按 ELF32/ELF64 布局读取头部偏移，解析 `.note.ABI-tag` 的 note 名称和四个 32 位描述字，不依赖 `readelf` 的文字标签。
- `patch_ident.py`：生成一个只用于静态读取的副本，把 `EI_OSABI` 改为 9、`EI_ABIVERSION` 改为 7，用来观察两个字节与已有 ABI-tag 相互独立。该副本绝不执行。

## 运行方式

只需本机已有两个 Docker 镜像，不会在运行时安装或拉取工具链：

```bash
bash run-all.sh
```

也可以分别运行：

```bash
docker run --rm -v "$PWD":/exp:ro -w /exp geek-eda:ccache bash run-x86.sh
docker run --rm -v "$PWD":/exp:ro -w /exp geek-eda:xv6 bash run-riscv.sh
```

编译临时目录由脚本自动清理，仓库只保留脚本，不保存二进制样本。

## 样本边界

- x86 样本来自 Ubuntu 24.04.5、gcc 13.3.0、GNU Binutils/readelf 2.42、glibc 2.39；`/bin/ls` 与 `/bin/true` 是该镜像内的 Ubuntu coreutils 程序。
- RISC-V 样本来自 `riscv64-unknown-elf` 13.2.0 裸机工具链，只做编译、链接和静态读取，没有在 RISC-V 硬件或模拟器上运行。
- 两个镜像均未安装 clang，因此没有 clang 对照样本；也没有 ARM/AArch64 交叉编译器，不对这些架构的具体标志位作实测结论。
- 修改过 `EI_OSABI`/`EI_ABIVERSION` 的文件仅用于验证静态解析，不是可运行的 ABI 兼容样本。
