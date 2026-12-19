# elf-pie-shared-object-dyn-type 实验包

**对应教程**：https://geek-doc.cn/concepts/elf/elf-pie-shared-object-dyn-type.html

用同一份 C 源码生成 `no-pie`、`pie` 和 `libsample.so` 三个 x86-64 Linux ELF 文件，对照 `ET_EXEC` 与 `ET_DYN`，并检查 `PT_INTERP`、入口地址、`DT_NEEDED`、`DT_SONAME`、`DT_DEBUG`、符号表和重定位记录。

## 文件

- `main.c`：调用共享库函数的示例程序。
- `sample.c`：导出 `sample_add` 和全局数据的共享库。
- `build-samples.sh`：记录工具版本、编译参数和文件大小，构建三个样本。
- `inspect_elf.py`：调用 `readelf -h/-l/-d/-s/-r`，计算 SHA-256，并自动检查关键差异。
- `results/run1.log`：2026-12-19 在 Linux x86-64 容器中的完整真实输出。

## 复现

```bash
docker run --rm -v "$PWD":/exp -w /exp geek-eda:xv6 bash build-samples.sh
```

也可以在具备 GCC、GNU Binutils 和 Python 3 的 x86-64 Linux 环境直接运行：

```bash
bash build-samples.sh
```

脚本只编译并调用 `readelf` 静态读取产物，不执行 `no-pie`、`pie` 或 `libsample.so`。结论对应日志中的 GCC 13.3.0、GNU ld/readelf 2.42 和 Ubuntu 24.04 用户态；不同架构、链接器、libc、裁剪方式或自定义链接脚本可能改变部分非本质特征。不要把 `PT_INTERP`、入口是否为 0 或 `DT_SONAME` 单独当作所有场景下的充分判据。
