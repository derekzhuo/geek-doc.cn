# gdb-lab

**对应教程**：[GDB 的四种目标：可执行文件、运行进程、core 与远程 target](https://geek-doc.cn/concepts/debug/gdb/basics/gdb-001-session-target-model.html)（文章上线后生效）。

这个目录保存 GDB 会话与目标模型系列共用的最小样本。`session_target` 是带 `-g -O0` 的 x86-64 C 程序，提供三种行为：

- `--demo N`：进入 `examine_value`，观察函数参数、局部变量与调用栈。
- `--idle SECONDS`：打印 PID 后休眠，供另一个 GDB 会话附加、查看、分离。
- `--crash`：写入空指针，在 `crash_at_null` 停下并生成 core。

`remote_target.elf` 是运行在 QEMU `virt` 机器上的最小 RISC-V 裸机程序，用来验证 QEMU gdbstub 远程调试。它不依赖 libc，也不需要启动完整操作系统。

## 容器内复现

已验证环境为 Ubuntu 24.04.5、GDB 15.1、gcc 13.3.0、glibc 2.39、QEMU 8.2.2。仓库提供的 `geek-eda:xv6` 镜像包含全部工具。在本目录执行：

```bash
docker run --rm --platform linux/amd64 \
  --cap-add=SYS_PTRACE \
  -v "$PWD:/work/gdb-lab" -w /work/gdb-lab \
  geek-eda:xv6 \
  bash scripts/run-session-targets.sh
```

`SYS_PTRACE` 用于附加非子进程；如果宿主机或容器安全策略仍拒绝附加，需要按本机 Docker 权限策略调整，不要把失败输出当成成功结果。脚本会重新编译，依次验证：

1. 加载可执行文件并运行到断点；
2. 附加运行中的 PID，查看栈和全局变量后分离；
3. 在 GDB 中用 `generate-core-file` 生成快照，再用“可执行文件 + core”离线查看；
4. 启动 QEMU gdbstub，由 `gdb-multiarch` 连接并在 `remote_loop` 停下；
5. 记录四个错误用法：没有可执行文件就 `run`、对 core 执行 `continue`、连接不可用的远程端点、附加已经退出的 PID。最后一个例子中，GDB 输出 `ptrace: No such process.`，但本次 `-batch` 退出码仍为 0，因此自动判断必须同时检查错误文本或目标栈。

单独执行 `make native` 只构建本机原生样本；`make all` 还需要 `riscv64-unknown-elf-gcc`。`make clean` 删除 `build/`，其中包含二进制、core 与模拟器日志，不应提交。

## 手工核对

```bash
make native
./build/session_target --demo 37

# 终端一：让进程保持运行
./build/session_target --idle 30

# 终端二：把 PID 换成终端一打印的值
gdb -q ./build/session_target -p <PID> \
  -ex 'bt 5' -ex 'print/x session_marker' -ex detach

# 崩溃并在 GDB 中生成 core
gdb -q ./build/session_target \
  -ex 'run --crash' \
  -ex 'generate-core-file /tmp/session-target.core'
gdb -q ./build/session_target /tmp/session-target.core -ex 'bt 5'
```

远程目标需要先启动 QEMU，再让 GDB 连接。端口 `2345` 没有监听者时，`target remote` 会失败；这与本地可执行文件的 `run` 不是同一种启动方式。

完整实测文本见 `results/2026-12-16-session-targets.log`。不同 GDB、内核、容器权限和模拟器版本的停止位置、警告与退出码可能不同；结论以本次记录的版本和 `-O0` 构建为准。
