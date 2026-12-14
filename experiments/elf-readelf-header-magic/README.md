# elf-readelf-header-magic 实验包

**对应教程**：https://geek-doc.cn/concepts/elf/elf-readelf-header-magic.html

配合教程《readelf -h Magic：从 16 字节 e_ident 读懂 ELF 文件头》的可复现实验，覆盖 ELF64/ELF32、小端/大端四类头部样本的字节级对照。

## 内容

- `build-samples.sh`：在 `geek-eda:ccache` 镜像内构建全部样本（动态可执行文件、可重定位 `.o`、共享库 `.so`、`-m32` 的 ELF32 目标），并依次输出 SHA-256、`od -A x -t x1z -v -N 64` 字节转储与 `readelf -h` 对照。
- `gen_elf_ident_sample.py`：手工构造最小 ELF32 头部（52 字节，只有 ELF 头、无程序头无节头）的生成器，先产小端样本验证解析，再翻转 `EI_DATA=2` 产大端样本。

## 运行方式

```bash
docker run --rm -v "$PWD":/exp -w /exp geek-eda:ccache bash build-samples.sh
```

构造样本仅用于静态字节解读，从未在任何机器上执行；仓内只保存脚本，不保存任何二进制产物。
