# elf-cross-architecture-readelf 实验包

**对应教程**：https://geek-doc.cn/concepts/elf/elf-cross-architecture-readelf.html

用同一份 C 源码生成 x86-64、AArch64、32 位 ARM 和 RISC-V 的可重定位目标文件，比较主机 `readelf` 与目标前缀 `readelf` 的输出，并读取 `e_flags`、数值化重定位类型、`.ARM.attributes`、`.riscv.attributes` 和 AArch64 BTI GNU property。

## 文件

- `reloc-demo.c`：包含外部函数调用、外部数据访问、已初始化数据和函数指针，用来产生多种重定位。
- `build-samples.sh`：构建四个架构的样本，记录工具版本、SHA-256、头部、重定位和属性，并逐字节比较主机与前缀工具的 `-h/-r/-A` 输出。
- `inspect_elf.py`：只读解析 ELF32/ELF64 头部和重定位表，输出 `e_flags`、架构专属节以及 `r_info` 中的符号索引和数字类型。
- `results/run1.log`：2026-12-21 的完整真实输出。

## 环境与复现

实验在 Linux x86-64 的 Ubuntu 24.04 容器中完成，GCC 为 13.3.0，GNU Binutils 为 2.42。三个交叉编译器来自 Ubuntu 的 `gcc-aarch64-linux-gnu`、`gcc-arm-linux-gnueabihf`、`gcc-riscv64-linux-gnu` 软件包。

在已安装这些工具和 Python 3 的 Linux 环境中：

```bash
bash build-samples.sh
```

只重新解析已有样本：

```bash
python3 inspect_elf.py aarch64.o arm.o riscv64.o
```

干净的 Ubuntu 24.04 容器可先安装最小交叉工具链：

```bash
apt-get update
DEBIAN_FRONTEND=noninteractive apt-get install -y --no-install-recommends \
  gcc-aarch64-linux-gnu gcc-arm-linux-gnueabihf gcc-riscv64-linux-gnu python3
bash build-samples.sh
```

脚本只编译并静态读取目标文件，不执行任何 ARM、AArch64 或 RISC-V 样本。因此结论只覆盖本次工具链生成的 ELF 结构，不代表程序已在目标硬件或目标操作系统上运行。不同 Binutils 版本、发行版配置、`-march/-mabi` 和链接方式可能改变重定位与属性；主机 `readelf` 能否显示目标类型名称，也取决于它是否包含对应后端。
