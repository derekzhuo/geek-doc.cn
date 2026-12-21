# ELF 入口、_start 与 main 关系实验

对应教程：https://geek-doc.cn/concepts/elf/elf-entry-point-start-main.html（文章上线后生效）

本实验用同一份最小 C 程序构建 PIE 与 no-pie 动态可执行文件，另做 strip 副本，并构建一个不依赖 libc、使用自定义入口的静态程序。通过 `readelf`、`nm`、`objdump` 和真实运行输出，核对 `e_entry`、`_start`、`main`、`__libc_start_main` 与 PLT/GOT 调用边界。

## 文件

- `main.c`：调用一次 `printf`，同时打印本次运行的 `main` 地址。
- `custom-entry.c`：x86-64 Linux 系统调用直接退出的自定义入口，不定义 `_start` 或 `main`。
- `run.sh`：构建、执行样本、读取头部/符号/段/重定位、反汇编并执行地址断言。
- `results/run1.log`：2026-12-22 的完整运行记录（容器 UTC 2026-12-21 17:16）。

编译产物位于临时构建目录，脚本退出时自动删除；设置 `KEEP_BUILD=1` 可保留。日志不包含主机名、账号或目录名。

## 复现

需要 Linux x86-64、GCC、GNU Binutils 和 Bourne Again Shell。自定义入口样例只支持 x86-64；其余分析命令也按该架构的地址与反汇编输出编写。

```bash
cd experiments/elf-entry-point-start-main
bash run.sh 2>&1 | tee results/run1.log
```

使用本次容器工具链：

```bash
docker run --rm \
  -v "$PWD":/exp \
  -w /exp \
  geek-eda:ccache \
  bash run.sh 2>&1 | tee results/run1.log
```

## 本次环境

- Linux x86_64 容器，Ubuntu 24.04 用户态。
- gcc 13.3.0（Ubuntu 13.3.0-6ubuntu2~24.04.1）。
- GNU readelf、nm、objdump、strip 均为 Binutils 2.42。
- glibc 2.39-0ubuntu8.9。
- `/proc/sys/kernel/randomize_va_space=2`。

构建参数为 `-O0 -Wall -Wextra`，PIE 使用 `-fPIE -pie`，no-pie 使用 `-fno-pie -no-pie`，均关闭 build-id。自定义入口使用 `-nostdlib -static -Wl,-e,custom_entry`。

## 关键结果

| 样本 | `e_entry` | `_start` | `main` | 说明 |
|---|---:|---:|---:|---|
| PIE | `0x1060` | `0x1060` | `0x1149` | 地址是相对加载基址的链接虚拟地址 |
| no-pie | `0x401050` | `0x401050` | `0x401136` | `ET_EXEC`，本次运行基址为 0 |
| PIE strip 副本 | `0x1060` | 普通符号表不可见 | 普通符号表不可见 | 入口保持不变，`.dynsym` 仍有导入符号 |
| 自定义入口 | `0x401000` | 无 | 无 | `e_entry` 对应 `custom_entry`，无 PT_INTERP |

PIE 两次真实运行得到：

```text
main_runtime=0x55ad72ca4149
main_runtime=0x55fdc8aa0149
```

分别减去 `main` 的链接值 `0x1149`，得到加载偏置 `0x55ad72ca3000` 与 `0x55fdc8a9f000`。再把偏置加到 `e_entry` 上，可推导出两次运行的入口地址分别为 `0x55ad72ca4060` 和 `0x55fdc8aa0060`；这两个入口运行值是按符号与基址计算的结果，不是调试器在入口处直接读取的 PC。

`__libc_start_main` 在 PIE 与 no-pie 中均为未定义动态符号。`_start` 的反汇编把 `main` 作为第一个参数传入，并通过 GOT 中的 `__libc_start_main` 地址发起调用；`main` 内部的 `printf` 则经过 `printf@plt` 和 `.rela.plt` 的 `JUMP_SLOT`。这些寄存器安排和 glibc 启动分层只对应本次 x86-64 glibc 样本，不能直接推广到所有架构、libc 或静态链接程序。

## 样本完整性

| 样本 | 大小（字节） | SHA-256 |
|---|---:|---|
| `start-main.pie` | 15880 | `7216e333b864a3f63081e859286c047f31a6c6bac57277d148f612c21f636ea3` |
| `start-main.nopie` | 15784 | `5a1fa66d84c6638e68224862c6ed1719f16f65b53a96a2a5e4082613ab8e884a` |
| `start-main.pie.stripped` | 14392 | `5a3aadaa806bf97ca97f9d2d454009d0ed2e36b90344e5e1e5a1897ebb6080c5` |
| `custom-entry` | 9080 | `a1e4d42d440c8ff49be506daf121249639ef10346f9062638ff61f92d714538b` |

编译器版本、发行版默认选项、链接器和源码变化都可能改变地址与哈希；它们用于核对本次日志对应的构建，不是其他环境必须复现的固定值。
