**对应教程**：<https://geek-doc.cn/crash/verilator-core-dump-gdb-backtrace.html>（文章上线后生效）

# Verilator DPI 崩溃与 core/GDB 对照实验

这个实验用一个最小 SystemVerilog 初始块调用 C++ DPI 函数。`+crash` 让 DPI 函数执行一次确定的空指针写入，`+normal` 走正常返回路径。脚本随后生成 ELF core，核对信号、DPI 帧、Verilator 包装帧、源码行、参数和局部变量，并比较剥离符号及错误的可执行文件。

## 依赖

- Linux x86-64，允许当前 shell 提高 `ulimit -c`
- Verilator、GNU make、g++、GDB、readelf/binutils、strip
- Ubuntu 24.04 上本次使用 Verilator 5.020、g++ 13.3.0、GDB 15.1、binutils 2.42

全新 Ubuntu 24.04 容器可这样安装并复现：

```bash
docker run --rm --platform linux/amd64 -v "$PWD:/work" -w /work ubuntu:24.04 \
  bash -c 'apt-get update && DEBIAN_FRONTEND=noninteractive apt-get install -y --no-install-recommends verilator g++ make gdb binutils && make verify'
```

也可以在已安装依赖的 Linux 环境直接执行：

```bash
make verify
```

只构建、不运行检查：

```bash
make debug release
```

单独运行已经构建好的场景：

```bash
./build/debug/Vtop +normal
mkdir -p run/debug
cd run/debug
ulimit -c unlimited
../../build/debug/Vtop +crash
gdb ../../build/debug/Vtop core
```

GDB 批处理命令保存在 `gdb/`，完整验证输出写入 `results/verify.log`。`make clean` 删除构建产物和本次运行目录，不删除验证日志。

## core 大小与系统前提

本次 `/proc/sys/kernel/core_pattern` 为 `core`，初始 `ulimit -c` 为 0；验证脚本只在崩溃子 shell 中执行 `ulimit -c unlimited`。实际生成的 `run/debug/core` 为 92,864,512 字节，约 88.6 MiB，具体大小随编译器、动态库和内存映射变化。请预留磁盘空间，不要把 core、可执行文件或 `build/` 提交到代码仓库。

如果没有生成 core，依次检查：

1. 当前进程的 core soft/hard limit，以及服务或容器自身的限制；
2. `/proc/sys/kernel/core_pattern` 是普通文件还是管道程序；
3. 崩溃时的工作目录是否可写、磁盘和 inode 是否充足；
4. 进程是否可 dump，是否自行注册了信号处理或调用过禁止 dump 的设置。

core 由内核按当前系统配置生成。不要修改宿主机的 `core_pattern` 来迁就这个实验。

## 本次结果与边界

正常路径退出码为 0，SystemVerilog 在 DPI 返回后打印 `SV_AFTER_DPI`，C++ testbench 打印 `TB_NORMAL_DONE`。崩溃路径的 shell 状态为 139，GDB 读到 `SIGSEGV`，第 0 帧是 `inspect_packet`，第 1 帧是生成的 `Vtop___024root____Vdpiimwrap_top__DOT__inspect_packet_TOP`，第 2 帧进入 `eval_initial`。本次 39 项断言全部通过。

调试构建使用 `-g -O0 -fno-omit-frame-pointer`，并在二次 make 时显式覆盖 Verilator 生成 Makefile 的 `OPT_FAST`、`OPT_SLOW`、`OPT_GLOBAL`，固定各生成文件的优化级别。5.020 的 `OPT_FAST`、`OPT_GLOBAL` 默认 `-Os`，`OPT_SLOW` 为空；默认规则把 `OPT_*` 放在 `CXXFLAGS`、`CPPFLAGS` 前，后置用户选项可以覆盖，显式赋值让实验不依赖这一顺序。剥离副本与调试副本的 Build ID 相同，但 `bt` 只剩地址和 `??`，参数、局部变量及源码行不可读。release 重新构建的 Build ID 不同；把它和调试构建的 core 混用会产生错误调用栈，本次 GDB 没有给出不匹配警告，因此需要主动比较 Build ID。

本次 Verilator 5.020 生成的是 C++ 调用帧，DWARF 行表中没有 `rtl/top.sv` 条目。正常结束时的 `$finish` 诊断仍会打印 `top.sv:8`，这不代表 GDB 拥有 SystemVerilog 源码行映射。其他 Verilator 版本、生成选项或后续源码可能不同，应以实际 `bt`、`info source` 和行表为准。这里的 DPI 函数直接链接进可执行文件，`info sharedlibrary` 不会把它列为独立的 `.so`。
