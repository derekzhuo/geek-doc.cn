# elf-readelf-header-type-machine-entry 实验包

**对应教程**：https://geek-doc.cn/concepts/elf/elf-readelf-header-type-machine-entry.html

配合教程《readelf Type Machine Entry：e_type、e_machine 与入口地址的三字段对照》的可复现实验，覆盖 ELF64 头部偏移 16 之后三个核心字段（`e_type` / `e_machine` / `e_entry`）的真实样本与构造样本对照。

## 内容

- `build-samples.sh`：在 `geek-eda:ccache` 镜像内完成全部实验——`gcc -c` 可重定位目标、默认 PIE 与 `-no-pie` 两类可执行文件、`-shared -fPIC` 共享库、`-static` 静态可执行、真实段错误 core 转储，并对每个样本输出 SHA-256、`od -A x -t x1z -v -N 64` 字节转储与 `readelf -h` 对照，最后用 `nm` / `objdump -d` 取证入口地址与 `_start`、`main` 的关系。
- `gen_elf64_header.py`：手工构造 64 字节最小 ELF64 头部（无程序头、无节头、无代码）的生成器，可指定 `e_type`、`e_machine`、`e_entry` 与端序，用于产出镜像内没有交叉工具链的 AArch64（183）、RISC-V（243）头部样本，以及 ET_CORE 头样本和带自定义入口地址的 ET_EXEC 头样本。

## 运行方式

```bash
docker run --rm -v "$PWD":/exp -w /exp geek-eda:ccache bash build-samples.sh
```

构造样本仅用于 `readelf` / `od` 的静态字段解读，从未在任何架构上执行；仓内只保存脚本，不保存任何二进制产物。真实 core 转储能否生成取决于容器的 `kernel.core_pattern` 与 `ulimit -c` 设置，脚本会如实打印环境探测结果，拿不到真 core 时以构造 ET_CORE 头样本替代并在输出中标注。
