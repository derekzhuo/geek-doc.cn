# gdb-lab

**对应教程**：

- [GDB 的四种目标：可执行文件、运行进程、core 与远程 target](https://geek-doc.cn/concepts/debug/gdb/basics/gdb-001-session-target-model.html)（文章上线后生效）。
- [GDB 启动参数全解：`--args`、`-q`、`-batch`、`-ex`、`-x` 与 `--pid`](https://geek-doc.cn/concepts/debug/gdb/basics/gdb-002-invocation-options.html)（文章上线后生效）。
- [GDB gdbinit 加载顺序与 auto-load 安全边界](https://geek-doc.cn/concepts/debug/gdb/basics/gdb-003-gdbinit-startup-security.html)（文章上线后生效）。
- [GDB 调试信息级别：`-g`、`-g3`、`-ggdb` 与宏可见性](https://geek-doc.cn/concepts/debug/gdb/basics/gdb-004-debug-info-g-levels.html)（文章上线后生效）。
- [GDB start run 怎么选：start、run、参数、环境变量与工作目录](https://geek-doc.cn/concepts/debug/gdb/basics/gdb-005-start-run-args-cwd.html)（文章上线后生效）。
- [GDB 第一个 C 程序调试闭环：断点、栈、变量与 continue](https://geek-doc.cn/concepts/debug/gdb/basics/gdb-006-first-debug-loop.html)（文章上线后生效）。
- [GDB 单步调试边界：step、next、finish、until 与 advance 的停止位置](https://geek-doc.cn/concepts/debug/gdb/basics/gdb-007-step-next-finish-until.html)（文章上线后生效）。
- [GDB continue 与 ignore：重复断点命中的跳过计数和边界](https://geek-doc.cn/concepts/debug/gdb/basics/gdb-008-continue-ignore-count.html)（文章上线后生效）。
- [GDB print 格式：/x、/d、/t、/f、/c 怎样改变值的解释](https://geek-doc.cn/concepts/debug/gdb/basics/gdb-009-print-format.html)（文章上线后生效）。
- [x 命令详解：GDB 按地址检查内存的单元、长度与格式](https://geek-doc.cn/concepts/debug/gdb/basics/gdb-010-examine-memory.html)（文章上线后生效）。
- [GDB display 与 printf：停止时自动显示和格式化输出](https://geek-doc.cn/concepts/debug/gdb/basics/gdb-011-display-printf.html)（文章上线后生效）。
- [GDB info registers：寄存器格式与 PC、SP、FP 的现场含义](https://geek-doc.cn/concepts/debug/gdb/basics/gdb-012-info-registers.html)（文章上线后生效）。
- [GDB info locals 与 info args：当前帧变量可见性](https://geek-doc.cn/concepts/debug/gdb/basics/gdb-013-info-locals-args.html)（文章上线后生效）。
- [GDB frame、up、down 与 frame apply：调用栈切换的作用域](https://geek-doc.cn/concepts/debug/gdb/basics/gdb-014-frame-up-down.html)（文章上线后生效）。
- [GDB quit、detach 与 kill：退出后进程是否继续](https://geek-doc.cn/concepts/debug/gdb/basics/gdb-015-quit-detach.html)（文章上线后生效）。
- [GDB attach 附加运行中进程：权限、暂停、detach 与生产风险](https://geek-doc.cn/concepts/debug/gdb/basics/gdb-016-attach-running-process.html)（文章上线后生效）。
- [GDB batch 模式与 -ex：无人值守执行和退出码](https://geek-doc.cn/concepts/debug/gdb/basics/gdb-018-batch-mode-ex.html)（文章上线后生效）。
- [GDB 命令历史、日志记录与分页控制：把调试现场完整留下](https://geek-doc.cn/concepts/debug/gdb/basics/gdb-019-logging-history.html)（文章上线后生效）。
- [GDB break 位置：函数、文件行、地址、标签与 C++ 全限定写法](https://geek-doc.cn/concepts/debug/gdb/breakpoints/gdb-021-break-locations.html)（文章上线后生效）。
- [tbreak 一次性断点：GDB 临时断点自删、once 语义与首次故障捕获实测](https://geek-doc.cn/concepts/debug/gdb/breakpoints/gdb-024-temporary-breakpoint.html)（文章上线后生效）。
- [rbreak 正则批量断点：GDB 符号匹配范围、符号爆炸控制与 C/C++ 实测](https://geek-doc.cn/concepts/debug/gdb/breakpoints/gdb-025-rbreak-regex.html)（文章上线后生效）。
- [hbreak 硬件断点：GDB 调试寄存器槽位限制与只读代码实测](https://geek-doc.cn/concepts/debug/gdb/breakpoints/gdb-026-hardware-breakpoint.html)（文章上线后生效）。

这个目录保存 GDB 会话与目标模型系列共用的最小样本。`session_target` 是带 `-g -O0` 的 x86-64 C 程序，提供三种行为：

- `--demo N`：进入 `examine_value`，观察函数参数、局部变量与调用栈。
- `--idle SECONDS`：打印 PID 后休眠，供另一个 GDB 会话附加、查看、分离。
- `--crash`：写入空指针，在 `crash_at_null` 停下并生成 core。

`invocation_options` 是启动参数实验使用的独立 C 程序。它逐项打印 `argv`，可用 `--exit-code N` 返回指定状态，用 `--abort` 触发 `SIGABRT`，也可用 `--idle SECONDS` 定时打印心跳，供 attach 与 detach 实验观察进程是否暂停。

`remote_target.elf` 是运行在 QEMU `virt` 机器上的最小 RISC-V 裸机程序，用来验证 QEMU gdbstub 远程调试。它不依赖 libc，也不需要启动完整操作系统。

## 容器内复现

已验证环境为 Ubuntu 24.04.5、GDB 15.1、gcc 13.3.0、glibc 2.39、QEMU 8.2.2。本次验证使用本地预构的 `geek-eda:xv6` 镜像；下列容器命令适用于已经构建或导入该镜像的环境。在本目录执行：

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

## 启动参数实验

启动参数实验只需要原生 `invocation_options`，不需要 RISC-V 编译器或 QEMU。已验证环境同样是 Ubuntu 24.04.5、GDB 15.1、gcc 13.3.0、glibc 2.39，编译选项为 `-g -O0 -Wall -Wextra -fno-omit-frame-pointer`。在本目录执行：

```bash
docker run --rm --platform linux/amd64 \
  --cap-add=SYS_PTRACE \
  -v "$PWD:/work/gdb-lab" -w /work/gdb-lab \
  geek-eda:xv6 \
  bash scripts/run-invocation-options.sh
```

脚本会重新编译 `build/invocation_options`，用 `-nx` 排除用户 `.gdbinit` 的干扰，依次记录：

1. 普通交互启动与 `-q` 的 banner 差异；
2. 多条 `-ex` 的顺序，以及 `-x` 命令文件与 `-ex` 在两种命令行排列下的实际顺序；
3. `--args` 对含空格、`$HOME`、通配符、空参数和后续 `-ex` 的完整传递；
4. `-batch` 自动退出、未知命令后的继续执行、程序退出码与 `SIGABRT`；
5. `-p` 附加期间心跳停止、`detach` 后恢复；
6. 对已经退出的 PID 使用 `--pid`，并比较后续成功 `-ex` 对 GDB 最终退出码的影响。

预期失败不会被脚本当成整次复现失败；每条命令的真实退出码都跟在 `[exit=N]` 后。完整记录见 `results/2026-12-16-invocation-options.log`。手工构建可执行 `make invocation`，命令文件位于 `scripts/invocation-options.gdb`。

## batch 模式与 -ex 实验

`batch_probe.c` 是无人值守命令序列的独立样本：默认循环三次并经过 `batch_observe`，可用 `--exit-code N` 返回指定状态，也可用 `--signal ABRT|TERM` 产生信号停止。`scripts/batch-breakpoints.gdb` 演示多行断点命令和自动 `continue`，`scripts/batch-error.gdb` 保留命令文件中途失败的对照。

在本目录执行：

```bash
docker run --rm --platform linux/amd64 \
  --cap-add=SYS_PTRACE \
  -v "$PWD:/work/gdb-lab" -w /work/gdb-lab \
  geek-eda:xv6 \
  bash scripts/run-gdb-batch-mode-ex.sh
```

也可在具备 GDB、gcc、make 的 Linux 环境运行 `make batch-mode-ex`，或先执行 `make batch-mode-ex-bin` 再手工组合 `-ex`。脚本固定使用 `-g -O0 -Wall -Wextra -fno-omit-frame-pointer` 和 `-nx`，覆盖多条 `-ex` 的顺序、`quit N` 截断后续命令、`-x` 与 `-ex` 的位置关系、断点后的停止与继续、命令文件错误是否继续、普通 inferior 退出码、`SIGABRT`/`SIGTERM`，以及 `-batch-silent` 下 GDB 输出、错误输出和 inferior 输出的区别。预期命令错误与非零退出码会逐项断言，不作为脚本本身的意外失败。

完整记录见 `results/2026-12-22-batch-mode-ex.log`。结论只覆盖记录中的 GDB、gcc、glibc、x86-64 原生单进程与 `-O0` 构建，不直接外推到其他 GDB 版本、远程 target 或多线程程序。

## 命令历史、日志与分页实验

`logging_probe.c` 提供 `INFERIOR_BEGIN`、`OBSERVE`、`INFERIOR_END` 三个程序输出标记和 32 项已知全局数据。`scripts/run-gdb-logging-history.sh` 会重新编译样本，分别检查 logging 的文件路径、覆盖与追加、redirect、错误路径、命令追踪、batch/管道/真实 PTY 的历史保存差异，以及分页器的出现和关闭。`scripts/gdb_pty_probe.py` 使用真实伪终端驱动交互会话，并核验 GDB 正常退出和 PTY EOF。

在本目录执行：

```bash
bash scripts/run-gdb-logging-history.sh
```

使用本地预构的 `geek-eda:xv6` 镜像时，也可执行：

```bash
docker run --rm --platform linux/amd64 \
  -v "$PWD:/work/gdb-lab" -w /work/gdb-lab \
  geek-eda:xv6 \
  bash scripts/run-gdb-logging-history.sh
```

完整实测见 `results/2026-12-22-logging-history.log`。结论只覆盖记录中的 GDB 15.1、gcc 13.3.0、glibc 2.39、x86-64 本地原生单进程与 `-O0` 构建；远程 target、独立 inferior 终端、core 和多线程场景需要另行确认输出去向。

## start、run 与启动上下文实验

`start_run_context.c` 打印完整参数向量、五个受控环境变量、进程当前目录，并可按相对路径读取文件；缺少路径参数或文件打不开时分别返回 64 和 65。脚本会重新编译样本，为每个 GDB 场景保存独立输出，再检查停止位置、参数顺序、环境状态、目录、具体错误诊断和退出码。

在本目录执行：

```bash
docker run --rm --platform linux/amd64 \
  -v "$PWD:/work/gdb-lab" -w /work/gdb-lab \
  geek-eda:xv6 \
  bash scripts/run-start-run-context.sh
```

也可在具备 GDB 15.1、gcc 13.3.0 和 make 的 Linux 环境运行 `make start-run-context`。脚本使用 `-nx` 排除用户初始化文件，固定编译选项 `-g -O0 -Wall -Wextra -fno-omit-frame-pointer`，并在 `build/start-run-context/` 下创建互相独立的 GDB 目录、inferior 目录和只有后者包含的 `context.txt`。

覆盖的行为包括：`start` 在 `main` 的临时断点停下、无断点的 `run` 直接运行到结束、已有普通断点时 `run` 停在对应函数、`continue` 后进程退出；`run ARGS` 与 `set args` 的参数覆盖、保留和清空；环境变量继承、覆盖、置空、移除以及跨进程退出后的会话保留；`pwd`/`cd` 与 `show cwd`/`set cwd` 的区别、显式目录跨启动保留及裸 `set cwd` 的恢复语义；缺少必需参数、相对文件打开失败和失效 `cd` 三类阴性对照，其中失效 `cd` 分别记录作为末条命令和后接成功命令时的 GDB 退出码。

预期 inferior 非零退出和 GDB 命令错误不会被当成整次脚本失败，但对应场景必须出现指定诊断。完整实测见 `results/2026-12-17-start-run-context.log`；结论只覆盖记录中的 GDB、glibc、原生进程与 `-O0` 构建，不直接外推到远程调试或其他版本。

## 第一个调试闭环实验

`first_debug_loop.c` 包含 `main`、`run_case` 和 `calculate_result` 三层调用。脚本分别在 `calculate_result` 函数和打印 `CALC_OBSERVE` 的源码行设置断点，启动后核对三个栈帧、函数参数和局部变量，切换到 `run_case` 读取 `caller_token`，再恢复执行并核对最终输出与正常退出。

在本目录执行：

```bash
make first-debug-loop
```

使用本地预构的 `geek-eda:xv6` 镜像时，可执行：

```bash
docker run --rm --platform linux/amd64 \
  -v "$PWD:/work/gdb-lab" -w /work/gdb-lab \
  geek-eda:xv6 \
  bash scripts/run-first-debug-loop.sh
```

脚本固定使用 `-g -O0 -Wall -Wextra -fno-omit-frame-pointer`，以 `-nx` 启动 GDB，并把二进制和场景输出放在 `build/first-debug-loop/`。除正常路径外，还检查两个边界：在 `calculate_result` 当前帧直接打印调用者的 `caller_token` 会得到 `No symbol ... in current context`，切到第 1 帧后才能读取；进程退出后再执行 `backtrace` 会得到 `No stack`。每项关键输出、命令顺序、命中次数和最终退出状态都有断言，失败时脚本非零退出。

完整实测见 `results/2026-12-17-first-debug-loop.log`。本次环境为 Ubuntu 24.04.5、GDB 15.1、gcc 13.3.0、glibc 2.39、x86-64；地址和进程号可以不同，源码行号以日志中的 `nl` 清单为准。

## 单步命令边界实验

`step_boundaries.c` 用 `run_case → enter_value` 的调用链和三次循环，比较 `step`、`next`、`finish`、无参数 `until`、带位置的 `until` 与 `advance`。脚本会在每个停止点核对函数、源码行、调用帧和变量，再检查程序输出与正常退出，而不是只检查 GDB 是否结束。

在本目录执行：

```bash
make step-boundaries
```

使用本地预构的 `geek-eda:xv6` 镜像时，可执行：

```bash
docker run --rm --platform linux/amd64 \
  -v "$PWD:/work/gdb-lab" -w /work/gdb-lab \
  geek-eda:xv6 \
  bash scripts/run-step-boundaries.sh
```

脚本固定使用 `-g -O0 -Wall -Wextra -fno-omit-frame-pointer` 和 `-nx`，构建及分场景输出位于 `build/step-boundaries/`。除了步入、步过、函数返回、循环退出和同帧位置目标，还覆盖两个容易误解的边界：跨帧的 `until 位置` 会等当前帧返回，而 `advance 位置` 可以停到另一帧；在最外层 `main` 执行 `finish` 会得到 `"finish" not meaningful in the outermost frame.`。`finish` 从 `enter_value` 返回时停在调用行，返回值进入 GDB 值历史，再执行一次 `next` 才完成调用赋值。

完整实测见 `results/2026-12-17-step-next-finish-until.log`。结论只覆盖该日志记录的 GDB、gcc、glibc、x86-64 原生进程和 `-O0` 小样本；递归、优化、内联和远程 target 需要另行验证。

## continue 与 ignore 重复命中实验

`continue_ignore.c` 的 8 次循环每次都会经过同一个 `HIT_EVENT` 源码行，另一行 `HIT_OTHER` 用于验证第二个断点。脚本分别覆盖运行前设置忽略数、当前停止后设置忽略数、`ignore 1 0` 清除、忽略数大于剩余命中、`continue N` 的 `N-1` 计数、`continue N` 覆盖已有忽略数、非断点停止后的 `continue N`、其他断点提前停止、临时断点首次命中后删除以及无效断点编号。

在本目录执行：

```bash
make continue-ignore
```

使用本地预构的 `geek-eda:xv6` 镜像时，可执行：

```bash
docker run --rm --platform linux/amd64 \
  -v "$PWD:/work/gdb-lab" -w /work/gdb-lab \
  geek-eda:xv6 \
  bash scripts/run-continue-ignore.sh
```

脚本固定使用 `-g -O0 -Wall -Wextra -fno-omit-frame-pointer` 和 `-nx`，构建及分场景输出位于 `build/continue-ignore/`。每个场景都是独立 GDB 会话，并核对停止时的 `i`、断点命中次数、剩余忽略数、程序输出和退出状态；全部 74 项断言通过时输出 `ALL_CONTINUE_IGNORE_ASSERTIONS_PASSED`。

完整实测见 `results/2026-12-18-continue-ignore-count.log`。在本次 GDB 15.1 中，从 `i=0` 的当前停止执行 `ignore 1 3` 后停在 `i=4`，而 `continue 3` 停在 `i=3`，因为后者把当前断点的忽略数设为 2。该结论只覆盖日志中的版本、x86-64 原生进程和 `-O0` 构建，不直接外推到多线程、远程 target、信号或条件断点。

## print 显示格式实验

`print_formats.c` 固定准备 `42`、`-1`、`0x3f800001`、`double pi`、字符 `A`、字符串指针和指向 `number` 的指针。脚本在最终结果打印语句前停下，分别检查 `/x`、`/d`、`/u`、`/o`、`/t`、`/z`、`/f`、`/c`、`/s` 和默认显示，再比较 C 强制类型转换、指针与解引用、值历史 `$1` 至 `$4`，以及未知格式、计数、宽度和 `/i` 的诊断。

在本目录执行：

```bash
make print-formats
```

使用本地预构的 `geek-eda:xv6` 镜像时，可执行：

```bash
docker run --rm --platform linux/amd64 \
  -v "$PWD:/work/gdb-lab" -w /work/gdb-lab \
  geek-eda:xv6 \
  bash scripts/run-print-formats.sh
```

脚本固定使用 `-g -O0 -Wall -Wextra -fno-omit-frame-pointer` 和 `-nx`，构建及分场景输出位于 `build/print-formats/`。每个正常场景最后都会 `continue`，核对程序输出的变量原值和正常退出；全部 75 项断言通过时输出 `ALL_PRINT_FORMAT_ASSERTIONS_PASSED`。

完整实测见 `results/2026-12-18-print-format.log`。本次环境为 Ubuntu 24.04.5、GDB 15.1、gcc 13.3.0、glibc 2.39、x86-64；`uint32_t` 和 `double` 的位模式、指针显示及诊断文字不直接外推到其他架构、GDB 版本或优化构建。

## x 命令与内存检查实验

`examine_memory.c` 准备已知字节序列、两个 32 位字、连续字符串、`float`、`double`、指针和一个小型校验函数。脚本在最终结果打印前停下，比较 `b/h/w/g` 四种单元、`o/x/d/u/t/c/f/s/i` 等格式、类型化地址表达式、负计数、零计数、省略地址和连续检查，并与 `print` 的数组、地址和解引用结果对照。

在本目录执行：

```bash
make examine-memory
```

使用本地预构的 `geek-eda:xv6` 镜像时，可执行：

```bash
docker run --rm --platform linux/amd64 \
  -v "$PWD:/work/gdb-lab" -w /work/gdb-lab \
  geek-eda:xv6 \
  bash scripts/run-examine-memory.sh
```

脚本固定使用 `-g -O0 -Wall -Wextra -fno-omit-frame-pointer` 和 `-nx`，构建及分场景输出位于 `build/examine-memory/`。每个正常场景最后都会 `continue`，核对程序输出的变量原值和正常退出；全部 70 项断言通过时输出 `ALL_EXAMINE_MEMORY_ASSERTIONS_PASSED`。

完整实测见 `results/2026-12-18-examine-memory.log`。在本次 GDB 15.1 中，`x/3s` 依次显示从 `text_pool`、`text_pool+4` 和 `text_pool+6` 开始的三个字符串，`x/4i` 显示四条指令；裸 `x` 在上一条 `x/4bx` 后继续显示四个字节，而 `x/x` 和带地址的 `x/bx` 省略计数时只检查一个对象。`x/1wx number` 将数值 42 当作地址并报告无法访问，`x/1wx &number` 才能读到变量内容。结论只覆盖日志中的版本、x86-64 原生进程和 `-O0` 构建，不直接外推到其他架构、远程 target 或优化代码。

## display 自动显示与 printf 格式化实验

`display_printf.c` 的三轮循环会改变 `counter`、`iteration` 和全局 `total`，`accumulate` 与 `record` 提供不同的函数作用域，另有字符串和浮点变量用于验证 GDB `printf`。脚本在循环断点、循环后断点和函数入口分别停止，核对自动显示的编号、`y/n` 状态、禁用与恢复、删除、跨帧不可求值及 `finish` 返回后的恢复，并比较 `print` 的值历史与 `printf` 的格式输出。

在本目录执行：

```bash
make display-printf
```

使用本地预构的 `geek-eda:xv6` 镜像时，可执行：

```bash
docker run --rm --platform linux/amd64 \
  -v "$PWD:/work/gdb-lab" -w /work/gdb-lab \
  geek-eda:xv6 \
  bash scripts/run-display-printf.sh
```

脚本固定使用 `-g -O0 -Wall -Wextra -fno-omit-frame-pointer` 和 `-nx`，构建及分场景输出位于 `build/display-printf/`。未运行程序时引用局部变量、拼写错误的表达式、无效显示编号、不支持的格式说明和缺少参数都会保留真实诊断；错误之后还会执行合法命令并检查 inferior 的最终输出。完整实测见 `results/2026-12-18-display-printf.log`，结论只覆盖记录中的 GDB 15.1、x86-64 原生进程和 `-O0` 构建，不直接外推到多线程、远程 target 或优化代码。

## info registers 与调用帧现场实验

`registers_frame.c` 提供 `leaf_probe`、`caller_probe` 和 `main` 三层调用，参数固定为 42。脚本分别在 `leaf_probe` 的原始入口和序言执行后的源码行停止：入口核对 `rdi=0x2a` 及十六进制、十进制、二进制格式，读取 `[rsp]` 中的返回地址；帧内核对 `rip/rsp/rbp`、`pc/sp/fp` 别名，以及 `[rbp]` 保存的旧 `rbp` 和 `[rbp+8]` 保存的返回地址。脚本还记录 `info all-registers xmm0`、`x/i $pc`、`x/gx $rbp`、`info frame`、两层 `bt` 和错误用法后的恢复。

在本目录执行：

```bash
make info-registers
```

使用本地预构的 `geek-eda:xv6` 镜像时，可执行：

```bash
docker run --rm --platform linux/amd64 \
  -v "$PWD:/work/gdb-lab" -w /work/gdb-lab \
  geek-eda:xv6 \
  bash scripts/run-info-registers.sh
```

O0 样本固定使用 `-g -O0 -Wall -Wextra -fno-omit-frame-pointer`；另用 `-g -O2 -Wall -Wextra -fomit-frame-pointer` 构建同一源码，核对该版本下函数序言没有建立 `rbp` 帧指针链。两个构建都会继续运行到 `REGISTERS_RESULT answer=222` 并正常退出。完整实测见 `results/2026-12-18-info-registers.log`，49 项断言通过时输出 `ALL_INFO_REGISTERS_ASSERTIONS_PASSED`。

未运行程序时读取寄存器、拼错寄存器名和把 `/x` 当作 `info registers` 的格式选项都是独立阴性对照。结论只覆盖 Ubuntu 24.04.5、GDB 15.1、gcc 13.3.0、glibc 2.39、x86-64 原生进程及上述构建选项，不直接外推到其他架构、GDB 版本、远程 target 或所有优化代码。

## info locals、info args 与当前帧可见性实验

`locals_args.c` 提供 `inspect_frame`、`middle_frame` 和 `main` 三层调用。内层参数为 `token=73`、`bias=47`，调用者的同名参数为 `token=42`，用于核对切换栈帧后同名符号的不同取值。内层还有块级变量 `block_value`、未初始化的 `result` 和文件作用域变量 `module_total`，分别覆盖词法作用域、初始化顺序与全局变量边界。

在本目录执行：

```bash
make info-locals-args
```

使用本地预构的 `geek-eda:xv6` 镜像时，可执行：

```bash
docker run --rm --platform linux/amd64 \
  -v "$PWD:/work/gdb-lab" -w /work/gdb-lab \
  geek-eda:xv6 \
  bash scripts/run-info-locals-args.sh
```

O0 构建固定为 `-g -O0 -Wall -Wextra -fno-omit-frame-pointer`，另用 `-g -O2 -Wall -Wextra -fomit-frame-pointer` 构建同一源码。脚本检查参数和局部变量、名称过滤、调用者与内层帧切换、块外 `No symbol`、无帧时的 `No frame selected`，以及 O2 中赋值前的 `result = <optimized out>` 和赋值后的 `result = 1313`。45 项断言通过时输出 `ALL_INFO_LOCALS_ARGS_ASSERTIONS_PASSED`。完整实测见 `results/2026-12-19-info-locals-args.log`，结论只覆盖记录中的 GDB 15.1、gcc 13.3.0、x86-64 原生进程及上述构建选项。

## frame、up、down 与 frame apply 实验

`frame_stack.c` 提供 `main → middle_frame → inner_observe` 三层调用，三帧的同名局部值 `frame_id` 分别为 300、200、100。程序停在内层打印语句前，可直接比较帧编号、当前选中帧、调用者源码位置和表达式求值上下文；只有内层存在 `caller_id`，用于观察批量命令遇到不可解析符号时的行为。

在本目录执行：

```bash
make frame-up-down
```

也可以直接运行：

```bash
bash scripts/run-frame-up-down.sh
```

使用本地预构的 `geek-eda:xv6` 镜像时，可执行：

```bash
docker run --rm --platform linux/amd64 \
  -v "$PWD:/work/gdb-lab" -w /work/gdb-lab \
  geek-eda:xv6 \
  bash scripts/run-frame-up-down.sh
```

构建固定使用 `-g -O0 -Wall -Wextra -fno-omit-frame-pointer`。脚本覆盖 `frame N`、无参数 `frame`、`up`、`down` 及偏移量、越界帧、失败后的选中状态、往返切换后的停止 PC，以及 `frame apply all`、`frame apply level`、按最内层帧数选择和 `-q`、`-c`、`-s` 选项；另与 `thread apply all` 对照。76 项断言通过时输出 `ALL_FRAME_UP_DOWN_ASSERTIONS_PASSED`。完整实测见 `results/2026-12-20-frame-up-down.log`，结论只覆盖记录中的 GDB 15.1、gcc 13.3.0、glibc 2.39、x86-64 原生单线程进程及上述构建选项。

## quit、detach 与 kill 实验

`process_lifecycle.c` 启动后写入本次进程的 PID，在 `lifecycle_observe` 入口停下；继续执行后会依次打印观察行、4 次生命周期 tick 和 `LIFECYCLE_DONE`，最后从 `main` 返回 0。每个场景使用独立 PID 文件，脚本只检查这些由本次样本写出的 PID，并在清理前核对 argv0 与首次观察时记录的 `/proc` 启动时间；缺少启动时间基线时拒绝发送清理信号，不按进程名清理其他进程。

在本目录执行：

```bash
make quit-detach
```

也可以直接运行 `bash scripts/run-quit-detach.sh`。使用本地预构的 `geek-eda:xv6` 镜像时，可执行：

```bash
docker run --rm --platform linux/amd64 \
  -v "$PWD:/work/gdb-lab" -w /work/gdb-lab \
  geek-eda:xv6 \
  bash scripts/run-quit-detach.sh
```

构建固定使用 `-g -O0 -Wall -Wextra -fno-omit-frame-pointer` 和 `-nx`。脚本覆盖没有活动 inferior 时的 `detach`、`kill` 和 `quit`，`quit 7` 的退出码，`detach` 后进程继续并走完正常返回路径，`kill` 后在同一 GDB 会话重新 `run` 并 `continue`，以及活动 inferior 下默认确认、`set confirm off` 和 `quit 7` 的处理。除 `-batch` 外，脚本还用 `script` 分配真实伪终端，分别记录交互模式下 `quit` 回答 `n` 后继续执行 `detach`，以及回答 `y` 后结束会话。

完整实测见 `results/2026-12-20-quit-detach.log`。结论只覆盖记录中的 GDB 15.1、gcc 13.3.0、glibc 2.39、x86-64 本地原生单进程和上述构建选项，不直接外推到多线程、远程 target、core、其他 GDB 版本或容器外进程。

## attach 附加运行中进程实验

`attach_target.c` 是独立的单线程心跳样本：打印 `START`、`READY` 后按固定间隔输出带单调时钟毫秒数的 `TICK` 行，最后输出 `DONE` 与信号计数；注册 `SIGUSR1` handler，在 `nanosleep` 被信号打断后打印 `SIGNAL=SIGUSR1`。每个场景通过 `--pid-file` 写出自己的 PID，脚本核对 argv0 与首次观察时记录的 `/proc` 启动时间后才发信号或清理，不按进程名清理。

在本目录执行：

```bash
make attach-target
```

也可以直接运行 `bash scripts/run-gdb-attach.sh`。附加非子进程需要容器允许 ptrace，使用本地预构的 `geek-eda:xv6` 镜像时，可执行：

```bash
docker run --rm --platform linux/amd64 \
  --cap-add=SYS_PTRACE \
  -v "$PWD:/work/gdb-lab" -w /work/gdb-lab \
  geek-eda:xv6 \
  bash scripts/run-gdb-attach.sh
```

构建固定使用 `-g -O0 -Wall -Wextra -fno-omit-frame-pointer` 和 `-nx`，脚本关闭 debuginfod。场景覆盖：`-p PID` 附加后的 `info inferiors`、调用栈与全局变量；附加期间 `/proc` 状态为 `t`、目标心跳暂停并在 `detach` 后出现明显的时间缺口；先加载可执行文件再用 `attach PID` 子命令；附加后 `quit`、`quit 7` 默认自动确认并 **detach** 而不是 kill，以及 `kill` 终止目标；不存在 PID 时 `ptrace: No such process.` 但 batch 退出码仍为 0；目标与 GDB 不同 uid、以及去掉 `CAP_SYS_PTRACE` 后在 `ptrace_scope=1` 下的拒绝与目标不受影响；同一进程已有 tracer 时第二个 GDB 附加失败；暂停期间发送 `SIGUSR1` 直到 `detach` 恢复后才进入 handler；非 batch 模式下的 `Attaching to process`/`Detaching from program` 文本。112 项断言全部通过时输出 `ALL_GDB_ATTACH_ASSERTIONS_PASSED`。

完整实测见 `results/2026-12-21-attach-running-process.log`。结论只覆盖记录中的 GDB 15.1、gcc 13.3.0、glibc 2.39、x86-64 单线程本地进程、`geek-eda:xv6` 容器与 `ptrace_scope=1`，不直接外推到容器外宿主机、多线程、远程 target 或其他 GDB 版本。

## gdbinit 与 auto-load 实验

初始化文件实验复用 `invocation_options`，但不会启动被调试进程。脚本把隔离的 `HOME`、`XDG_CONFIG_HOME`、两个项目目录和 objfile 伴随脚本放在 `build/gdbinit-startup/`，不会读写宿主机用户的 `~/.gdbinit`。为了验证系统级初始化文件的真实顺序，下面的容器命令把 `scripts/gdbinit/system.gdb` 只读挂载为一次性容器的 `/etc/gdb/gdbinit`，不会修改镜像或宿主机：

```bash
docker run --rm --platform linux/amd64 \
  -v "$PWD:/work/gdb-lab" -w /work/gdb-lab \
  -v "$PWD/scripts/gdbinit/system.gdb:/etc/gdb/gdbinit:ro" \
  geek-eda:xv6 \
  bash scripts/run-gdbinit-startup.sh
```

脚本依次核对：

1. 系统、用户、`-ix`/`-iex`、当前目录项目 `.gdbinit`、普通 `-x`/`-ex` 的实际顺序；
2. `-nx` 与 `-n` 对系统、用户和项目初始化文件的排除，`-nh` 对用户文件的单独排除，以及显式 `-ix`/`-iex`/`-x`/`-ex` 仍然执行；
3. 未授权项目 `.gdbinit` 的警告和跳过，普通 `-ex` 授权为时过晚，`-iex` 提前授权后加载成功；
4. 精确文件信任与目录信任的范围差异、显式 `source` 与自动加载的区别、`set auto-load local-gdbinit off`；
5. 默认 `auto-load safe-path` 和 `scripts-directory`，以及 `set auto-load safe-path` 的替换语义；
6. objfile 的 `-gdb.gdb` 脚本在“不在搜索目录”“找到但未授信”“搜索且授信”“关闭 gdb-scripts”四种条件下的结果。

每个场景都检查关键标记、警告文本和 GDB 退出码；预期拒绝不会被当成脚本失败，断言不满足时脚本以非零状态结束。完整实测见 `results/2026-12-17-gdbinit-startup.log`。在普通 Linux 环境直接运行 `make gdbinit` 后执行脚本时，如果 `/etc/gdb/gdbinit` 没有实验标记，脚本会跳过系统级标记断言，其余隔离场景仍会执行；不要为了补这项断言而修改宿主机的系统 GDB 配置。

## 调试信息级别实验

`debug_info_levels.c` 用同一个小型 C 样本比较无 `-g`、`-g0`、`-g1`、`-g2`、裸 `-g`、`-g3`、`-ggdb`、`-ggdb3`，另建一个 `-O2 -g2` 产物观察优化对变量位置的影响。除调试级别和单独标明的优化组外，所有产物都使用 `-O0 -Wall -Wextra -fno-omit-frame-pointer`，直接从同一个源文件编译并链接，不做 strip。

在已安装 GDB、gcc、readelf、make 的 Ubuntu 24.04 环境执行：

```bash
make debug-info-levels
```

使用本地预构的 `geek-eda:xv6` 镜像时，可在本目录执行：

```bash
docker run --rm --platform linux/amd64 \
  -v "$PWD:/work/gdb-lab" -w /work/gdb-lab \
  geek-eda:xv6 \
  make debug-info-levels
```

脚本会重新创建 `build/debug-info-levels/`，记录每个未剥离可执行文件的字节数、`.debug_*` 与 `.symtab` 节区、`text/data/bss` 和运行输出，再用 GDB 核对源码行、参数、局部变量、结构体类型及宏。无调试信息、缺少局部变量和缺少宏定义都是预期阴性对照；脚本检查实际诊断文本，而不是只看 GDB 退出码。全部断言通过时末尾输出 `ALL_DEBUG_INFO_ASSERTIONS_PASSED`，否则以非零状态结束。

首次完整实测见 `results/2026-12-17-debug-info-levels.log`；加强调用帧区域和两个宏的缺失断言后的复跑见 `results/2026-12-17-debug-info-levels-strengthened.log`。两次记录除断言明细和 UTC 开始时间外，构建、体积与 GDB 输出一致。文件体积是该样本在 GCC 13.3.0、binutils 2.42 下的链接结果，包含 ELF 头、对齐和 `.symtab`，不能当作其他工程的固定开销比例。`-ggdb` 选择面向 GDB 的调试格式与扩展，不等同于 `-g3`；需要宏信息时应显式使用 `-g3` 或 `-ggdb3`。

## 断点位置解析实验

`break_locations_c.c` 覆盖函数、`文件:行`、空行重定位、`*地址` 和 C 标签；`break_locations_cpp.cpp` 覆盖命名空间、嵌套命名空间、重载集合与完整参数签名。脚本先编译两个 `-g -O0 -no-pie` 样本，从源码提取行号、从 `nm` 提取地址，再为每个场景启动独立 GDB 会话，核对断点表、实际停止位置、PC、变量、调用栈和命中次数。

在本目录执行：

```bash
bash scripts/run-break-locations.sh
```

使用已有的 `geek-eda:xv6` 本地镜像时，也可执行：

```bash
docker run --rm --platform linux/amd64 \
  -v "$PWD:/work/gdb-lab" -w /work/gdb-lab \
  geek-eda:xv6 \
  bash scripts/run-break-locations.sh
```

脚本以 `-nx` 启动 GDB，关闭 debuginfod、分页、确认提示和 pending breakpoint。无效函数、越界行号和裸标签是阴性对照；GDB 批处理退出码只代表给出的完整命令序列，不能替代错误文本和断点表检查。完整记录见 `results/2026-12-23-break-locations.log`，本次 114 项断言全部通过。结论限定于 Ubuntu 24.04.5、GDB 15.1、GCC/G++ 13.3.0、x86-64 与 `-O0` 原生调试；其他版本的地址、行号和回显可能不同。

## rbreak 正则批量断点实验

`rbreak_regex.c` 提供六个 `cache_` 函数、两个名字中嵌有 `cache_` 的诱饵函数（`recache_get`、`prefetch_cache_reset`）、一个含 `main` 子串的 `domain_report`，以及若干无关函数；`rbreak_regex.cpp` 提供 `alpha`/`beta` 命名空间下的重载与同名函数、`Worker` 类的两个 `run` 重载和 `stop`，以及 `recompute`、`precompute_fast` 两个诱饵。脚本编译两个 `-g -O0` 样本，先打印 `nm` 原始符号，再启动 20 个独立 GDB 会话，覆盖非锚定与锚定匹配、`rbreak main` 误伤 `domain_report`、`rbreak .` 的 22 个断点（13 个源码函数加 9 个运行时/PLT 桩）、`rbreak (` 在 C/C++ 下的 0 与 12 之差、`rbreak file:regex` 前缀、未知文件名静默零匹配、非法正则诊断、命中后 `disable`/`delete` 清理，以及 C++ 下的命名空间前缀、带参数列表的精确重载、`^alpha::compute$` 与 `^Worker::run$` 锚定失败、`nm` 修饰名 `_ZN...` 不匹配。脚本还对照了 `rbreak -qualified` 在 GDB 15.1 中被当作正则而零匹配，与 `break -qualified` 生成一个含两个位置的断点之间的差别。

在本目录执行：

```bash
bash scripts/run-rbreak-regex.sh
```

使用已有的 `geek-eda:xv6` 本地镜像时，也可执行：

```bash
docker run --rm --platform linux/amd64 \
  -v "$PWD:/work/gdb-lab" -w /work/gdb-lab \
  geek-eda:xv6 \
  bash scripts/run-rbreak-regex.sh
```

脚本固定使用 `-g -O0 -std=c11`、`-g -O0 -std=c++17`、`-Wall -Wextra -fno-omit-frame-pointer` 与 `-nx`，关闭 debuginfod、分页、确认提示和 pending breakpoint。207 项断言全部通过时输出 `ALL_RBREAK_REGEX_ASSERTIONS checks=207 failures=0`，失败时脚本非零退出。完整实测见 `results/2026-12-23-rbreak-regex.log`；结论只覆盖该日志记录的 GDB 15.1、GCC/G++ 13.3.0、glibc 2.39、x86-64 原生进程与上述构建选项。

## hbreak 硬件断点槽位与只读代码实验

`hbreak_probe.c` 准备五个叶子函数 `slot_one` 到 `slot_five`（用于占满四个调试寄存器槽位）、单函数 `probe_single`，以及把 x86-64 机器码 `mov eax, 42; ret` 写入文件后以 `PROT_READ | PROT_EXEC`、`MAP_SHARED` 映射执行的 `rocode` 模式。脚本在 Ubuntu 24.04.5、GDB 15.1、gcc 13.3.0、glibc 2.39 的 `geek-eda:xv6` 容器里运行，编译固定 `-g -O0 -std=c11 -Wall -Wextra -fno-omit-frame-pointer`，全部场景使用 `-nx` 并关闭 debuginfod、分页、确认提示与 pending breakpoint。

在本目录执行：

```bash
bash scripts/run-hardware-breakpoint.sh
```

使用已有的 `geek-eda:xv6` 本地镜像时，也可执行：

```bash
docker run --rm --platform linux/amd64 --cap-add=SYS_PTRACE \
  -v "$PWD:/work/gdb-lab" -w /work/gdb-lab \
  geek-eda:xv6 \
  bash scripts/run-hardware-breakpoint.sh
```

脚本覆盖 11 个场景：进程未启动时 `hbreak` 报 `No hardware breakpoint support in the target.`，`start` 之后 `hbreak probe_single` 成功命中并显示 `hw breakpoint  keep y`，与 `break probe_single` 的 `breakpoint  keep y` 对照；五个 `hbreak` 请求中第一个未获槽位的 6 号在 `continue` 时触发 `Cannot insert hardware breakpoint 6.` 与 `You may have requested too many hardware breakpoints/watchpoints.`，而删除或禁用其中一个后新 `hbreak` 可以正常命中；只读映射页上软件 `break *$roaddr` 报 `Cannot insert breakpoint 2.` 与 `Cannot access memory at address ...`，换成 `hbreak *$roaddr` 则停在映射入口并最终输出 `ROCODE_RET=42`；另记录未知函数、越界行号、裸 `hbreak` 与 `hbreak *0x0` 被接受但本次运行未触发的阴性对照。115 项断言全部通过时输出 `ALL_HARDWARE_BREAKPOINT_ASSERTIONS checks=115 failures=0`，失败时脚本非零退出。完整实测见 `results/2026-12-23-hardware-breakpoint.log`；结论只覆盖该日志记录的 GDB 15.1、gcc 13.3.0、glibc 2.39、x86-64 容器进程与上述构建选项，在进程启动前下 `hbreak` 失败的行为属于 GDB 15.1 的当前 target 判定，换版本或换 target 需要重新确认。

## 软件断点 int3 插入、恢复与只读代码页实验

`swbreak_probe.c` 提供 `probe_single`（被软件断点改写指令）、从被调试进程内部读一个字节的 `peek_byte`、一条裸 `int3` 紧接 `mov eax, 42; ret` 的 `trapcode` 模式，以及三种只读可执行映射：`shared`（`O_RDONLY` 文件、`MAP_SHARED`、`PROT_READ | PROT_EXEC`）、`anonrx`（匿名页先写后 `mprotect` 成只读可执行）与 `privfile`（`O_RDONLY` 文件、`MAP_PRIVATE`、`PROT_READ | PROT_EXEC`）；另有 `single` 与 `twice` 两种调用模式。脚本固定 `-g -O0 -std=c11 -Wall -Wextra -fno-omit-frame-pointer`，以 `-nx` 启动 GDB 并关闭 debuginfod、分页、确认提示与 pending breakpoint；`scripts/proc-byte.gdb` 提供 `raw-byte` 命令，经 `/proc/<pid>/mem` 读取真实字节，绕开 GDB 对已插入断点的影子字节遮罩。

在本目录执行：

```bash
bash scripts/run-software-int3.sh
```

使用已有的 `geek-eda:xv6` 本地镜像时，也可执行：

```bash
docker run --rm --platform linux/amd64 --cap-add=SYS_PTRACE \
  -v "$PWD:/work/gdb-lab" -w /work/gdb-lab \
  geek-eda:xv6 \
  bash scripts/run-software-int3.sh
```

脚本覆盖 13 个场景：默认 `always-inserted off` 下停在断点时内存已恢复原字节（入口 `break *probe_single` 读到 `0xf3`），`break probe_single` 跳过 11 字节 prologue 后停在 `probe_single+11`；`set breakpoint always-inserted on` 时 `/proc/<pid>/mem` 在该地址读到 `0xCC`（`0xcc`），而 GDB 自己的 `x`/`p` 仍显示原字节；`stepi` 跨过断点后启用状态下该地址重新变成 `0xCC`、`disable` 或 `delete` 后恢复原字节、`enable` 后重新写回；裸 `int3` 命中时 `rip` 等于 `int3` 地址加 1；`MAP_SHARED` 只读文件页（`r-xs`）上软件 `break *$addr` 在 `continue` 时报 `Cannot insert breakpoint 2.` 与 `Cannot access memory at address ...`，同页 `hbreak *$addr` 可命中；`r-xp` 私有匿名页与 `MAP_PRIVATE` 私有文件页上软件断点均能写入 `0xCC` 并命中返回 42；`break *0x0` 设置时被接受、`run` 时才报插入失败，未知函数、越界行号、裸 `break` 立即报错。155 项断言全部通过时输出 `ALL_SOFTWARE_INT3_ASSERTIONS checks=155 failures=0`，失败时脚本非零退出。完整实测见 `results/2026-12-24-software-int3.log`；结论只覆盖该日志记录的 GDB 15.1、gcc 13.3.0、glibc 2.39、x86-64 容器进程与上述构建选项，未验证多线程、其他内核/容器安全策略、`-O2`、其他映射形态或其他 GDB 版本。

## watch 写入观察点定位「谁改了变量」实验

`watchpoint_probe.c` 提供五个模式：`counter` 用 `bump_a`、`bump_b`、`bump_c` 依次改写全局 `g_counter` 并穿插 `peek_counter` 只读访问，`scope` 在 `inner_scope` 内改写局部变量 `local`，`rw` 对 `g_probe` 执行固定三次写与三次读，`big` 改写 16 字节数组 `g_big`，`wide` 依次写 `g_slot0` 到 `g_slot4`。两个脚本共用此样本，固定 `-g -O0 -std=c11 -Wall -Wextra -fno-omit-frame-pointer` 与 `-nx`，并关闭 debuginfod、分页、确认提示与 pending breakpoint。

在本目录执行：

```bash
bash scripts/run-watch-write.sh
```

使用已有的 `geek-eda:xv6` 本地镜像时，也可执行：

```bash
docker run --rm --platform linux/amd64 --cap-add=SYS_PTRACE \
  -v "$PWD:/work/gdb-lab" -w /work/gdb-lab \
  geek-eda:xv6 \
  bash scripts/run-watch-write.sh
```

脚本覆盖 9 个场景：硬件 `watch g_counter` 先报 `Hardware watchpoint 2: g_counter`，三次命中分别给出 `Old/New` 0→3、3→8、8→7 与 `bt` 中的 `bump_a`/`bump_b`/`bump_c`，配合 `disassemble /m bump_a` 与 `info registers rip` 可见停止在写入指令 `mov %eax,0x2e9b(%rip)` 之后的 `<bump_a+28>`；`peek_counter` 的两次只读访问只报软件断点 1、不触发写观察点；`set can-use-hw-watchpoints 0` 下 `watch` 降级为 `Type=watchpoint` 的软件观察点，停止行与 `Old/New` 一致；局部变量 `local` 在作用域内可以命中三次，离开块时 GDB 报 `Watchpoint 2 deleted because the program has left the block in which its expression is valid.`，而在进入作用域前 `watch local` 直接报 `No symbol "local" in current context.`；`watch g_counter + 1` 在停止时重算表达式；16 字节 `g_big` 的两端写入都能命中并给出覆盖整段数组的 `Old/New`（每个 x86-64 硬件槽位至多覆盖 8 字节，本次未直接读调试寄存器，不对其具体槽位数作定量断言）；5 个 4 字节硬件观察点全部创建成功但 `continue` 报 `Could not insert hardware watchpoint 6.` 与 `You may have requested too many hardware breakpoints/watchpoints.`，`delete 6` 后其余命中并正常退出；未知符号与裸 `watch` 当场拒绝。107 项断言全部通过时输出 `ALL_WATCH_WRITE_ASSERTIONS checks=107 failures=0`，失败时脚本非零退出。完整实测见 `results/2026-12-26-watch-write.log`；结论只覆盖该日志记录的 GDB 15.1、gcc 13.3.0、glibc 2.39、x86-64 容器进程与上述构建选项，未验证多线程、`-O2`、其他内核/容器安全策略或其他 GDB 版本。

## rwatch、awatch 与读写观察点区别实验

在本目录执行：

```bash
bash scripts/run-rwatch-awatch.sh
```

使用已有的 `geek-eda:xv6` 本地镜像时，也可执行：

```bash
docker run --rm --platform linux/amd64 --cap-add=SYS_PTRACE \
  -v "$PWD:/work/gdb-lab" -w /work/gdb-lab \
  geek-eda:xv6 \
  bash scripts/run-rwatch-awatch.sh
```

脚本在 `rw` 模式的固定三次写与三次读序列上对比三种观察点：`watch g_probe`（`hw watchpoint`）只停在 3 次写之后，给出 `Old/New` 0→11、11→22、22→33；`rwatch g_probe`（`read watchpoint`）只停在 3 次序列读加 `main` 里 `printf` 参数求值的 1 次读之后，给出 `Value = 11/22/33/33`，不出现 `Old/New`；`awatch g_probe`（`acc watchpoint`）两者都停，共 7 次，分别给出 3 组 `Old/New` 与 4 组 `Value`。配合 `disassemble /m rw_sequence` 与 `info registers rip`，三类观察点都停在访问指令的**下一条**指令（写后 `+18/+40/+70`，读后 `+24/+46/+76`）。`p g_probe` 是调试器经 ptrace 读内存，不触发 `rwatch`；`set can-use-hw-watchpoints 0` 下 `rwatch`/`awatch` 均报 `Can't set read/access watchpoint when hardware watchpoints are disabled.`，说明读/访问观察点必须依赖硬件；`watch` 与 `rwatch` 叠加同一地址需两个槽位、停止消息交替，而一个 `awatch` 加四个 `watch` 共 5 个请求在 `continue` 时触发槽位上限；五个 `rwatch` 同样受 4 槽限制且该场景 `[gdb_exit=1]`；未知符号、越界局部变量与裸 `rwatch` 当场被拒。109 项断言全部通过时输出 `ALL_RWATCH_AWATCH_ASSERTIONS checks=109 failures=0`，失败时脚本非零退出。完整实测见 `results/2026-12-26-rwatch-awatch.log`；结论只覆盖该日志记录的 GDB 15.1、gcc 13.3.0、glibc 2.39、x86-64 容器进程与上述构建选项，未验证多线程、`-O2`、其他内核/容器安全策略或其他 GDB 版本。

## catch throw / catch catch 捕获 C++ 异常抛出与传播实验

`src/catch_exception_probe.cpp` 提供六个模式：`throw` 由 `catcher_outer → middle`（带 `FrameGuard` 析构观察哨）`→ thrower` 抛出 `Payload{42, "payload-from-thrower"}`；`other` 抛出第二种异常类型 `OtherError{7}`；`rethrow` 在内层 `catch` 打印后 `throw;` 重抛、由外层 `catch` 接住；`loop` 循环 3 次抛出并当场捕获 `Payload{i*11, "loop"}`；`noexcept` 在 `noexcept` 函数 `must_not_throw()` 内抛出、必然走 `std::terminate`；`quiet` 是无异常路径。脚本固定 `-g -O0 -std=c++17 -Wall -Wextra -fno-omit-frame-pointer` 与 `-nx`，关闭 debuginfod、分页、确认提示与 pending breakpoint。

在本目录执行：

```bash
bash scripts/run-gdb031-catch-throw.sh
```

使用已有的 `geek-eda:xv6` 本地镜像时，也可执行：

```bash
docker run --rm --platform linux/amd64 --cap-add=SYS_PTRACE \
  -v "$PWD:/work/gdb-lab" -w /work/gdb-lab \
  geek-eda:xv6 \
  bash scripts/run-gdb031-catch-throw.sh
```

脚本覆盖 11 个场景：`catch throw` 停在 `__cxa_throw`，`bt` 回溯到 `thrower` 第 37 行，`p $_exception` 给出 `{code = 42, msg = "payload-from-thrower\000\000\000"}`，`$rdi` 与 `&$_exception` 同为异常对象地址 `0x55555556b330`，`$rsi` 指向 `typeinfo for Payload`，`frame 1`/`frame 2` 的 `info locals` 分别看到 `local_marker = 420` 与 `guard = {name = ... "middle"}`；`catch catch` 单独使用时只在 `__cxa_begin_catch` 停（`catcher_outer` 第 49 行），`UNWIND guard middle` 在停点之前已打印，不出现抛点停止；两者同下时抛点先停、`UNWIND` 夹在两个停点之间、捕获点后停，两个 catchpoint 的命中计数各为 1。`catch throw Payload` 在 `info breakpoints` 里显示 `matching: Payload` 并命中，换成 `catch throw OtherError` 则不报错也不停；`OtherError` 模式用两个带过滤的 catchpoint 各命中一次，`$_exception` 为 `{id = 7}`。`catch rethrow` 场景依次停在 `__cxa_throw`（`:74`）、`__cxa_begin_catch`（`:75`）、`__cxa_rethrow`（`:78`，`$_exception` 为 code 9）与第二次 `__cxa_begin_catch`（`:80`），命中计数为 throw 1、rethrow 1、catch 2，`catch throw` 不在重抛时重复命中。`loop` 模式 `catch throw` 命中 3 次（code 0/11/22），三次 `$rdi` 是同一地址。`quiet` 模式两个 catchpoint 零命中；`noexcept` 模式 `catch throw` 命中在 `must_not_throw` 第 101 行，继续后 `catch catch` 在 `__cxa_call_terminate` 内部命中两次，程序仍以 `Program terminated with signal SIGABRT, Aborted.` 结束且不出现 `MAIN_DONE`，该场景 `[gdb_exit=0]`。`info catch` 在 GDB 15.1 报 `Undefined info command: "catch".  Try "help info".`，`catch nosuch` 报 `Undefined catch command: "nosuch".  Try "help catch".`，`catch throw Payload extra` 把多余词并入正则（`matching: Payload extra`）从而失败不匹配。176 项断言全部通过时输出 `ALL_CATCH_THROW_ASSERTIONS checks=176 failures=0`，失败时脚本非零退出。完整实测见 `results/2026-12-28-catch-cpp-exceptions.log`；结论只覆盖该日志记录的 GDB 15.1、G++ 13.3.0、glibc 2.39、x86-64 容器进程与上述构建选项，未验证多线程、`-O2`、其他 libstdc++ 版本或其他内核/容器安全策略。

## 观察点作用域、地址生命周期与局部变量失效实验

`src/watchpoint_scope.c` 提供两个模式：`scope` 先由 `inner_scope` 把 `volatile int local` 从 100 改成 101、102，紧接着 `reuse_stack` 用同形栈帧改写 `volatile int other`（200、201、202），随后 `pointer_scope` 经局部指针 `p` 写全局 `g_target` 两次（`*p = 10`、`*p = 20`）再直接写 `g_target = 30`，最后 `final_mark` 收尾，输出 `SCOPE_DONE sink=305 g_target=30`；`slots` 模式先由 `slot_owner` 写 `hole_a`/`hole_b`/`hole_c` 三个局部量（1、2、3），再由 `write_slots` 写 `g_slot[0..3]`，输出 `SLOTS_DONE sink=6 g=1,2,3,4`。脚本固定 `-g -O0 -std=c11 -Wall -Wextra -fno-omit-frame-pointer` 与 `-nx`，关闭 debuginfod、分页、确认提示与 pending breakpoint，并开启 `set trace-commands on`。

在本目录执行：

```bash
bash scripts/run-gdb030-watchpoint-scope.sh
```

使用已有的 `geek-eda:xv6` 本地镜像时，也可执行：

```bash
docker run --rm --platform linux/amd64 --cap-add=SYS_PTRACE \
  -v "$PWD:/work/gdb-lab" -w /work/gdb-lab \
  geek-eda:xv6 \
  bash scripts/run-gdb030-watchpoint-scope.sh
```

脚本覆盖 9 个场景：`watch local` 在 `inner_scope` 内报 `Hardware watchpoint 2: local` 并命中三次（`Old/New` 0→100、100→101、101→102），离开代码块时 GDB 打印 `Watchpoint 2 deleted because the program has left the block in which its expression is valid.`，`info watchpoints` 变 `No watchpoints.`；`watch -l local` 报 `Hardware watchpoint 3: -location local`，出块后不删除，`reuse_stack` 复用同一栈槽时以 `102→200`、`200→201`、`201→202` 等 7 次命中误触发；`watch *p` 盯住全局 `g_target` 仍因表达式引用局部 `p` 在出块时被删除（三次命中 0→10、10→20、20→30），而 `watch -location *p` 跨块驻留，`final_mark` 处仍在 `info watchpoints` 表中并记为 `breakpoint already hit 3 times`；`stale_location_slots` 中三个失效的 `-location hole_*` 观察点仍占硬件槽，与随后 `watch g_slot[0]`、`g_slot[1]`、`g_slot[2]` 合计六个请求，`continue` 才报 `Warning:`、`Could not insert hardware watchpoint 4.`、`Could not insert hardware watchpoint 5.`、`Could not insert hardware breakpoints:`、`You may have requested too many hardware breakpoints/watchpoints.` 与 `Command aborted.`，`delete 3 4 5` 后余下三个观察点恢复正常命中（0→1、0→2、0→3）并退出；`set can-use-hw-watchpoints 0` 下软件观察点 `Type` 变为 `watchpoint`，作用域规则不变——`watch local` 同样出块即删，`watch -l local` 同样跨块在 `reuse_stack` 命中；在 `reuse_stack` 内再敲 `watch local`、`watch -l local`、`watch local + g_target`、`watch *p` 均当场报 `No symbol ... in current context.` 且不建表项；`address_literal_watch` 从 `inner_scope` 抄下 `p &local` 的地址 `0x7fffffffeacc`，进 `reuse_stack` 后 `p &other` 给出同一地址（`p local` 报 `No symbol`），用 `watch -l *(int*)$1` 建观察点会在 `other` 上命中 `102→200`、`200→201`、`201→202` 三次。162 项断言全部通过时输出 `ALL_WATCHPOINT_SCOPE_ASSERTIONS checks=162 failures=0`，失败时脚本非零退出。完整实测见 `results/2026-12-28-watchpoint-scope.log`；结论只覆盖该日志记录的 GDB 15.1、gcc 13.3.0、glibc 2.39、x86-64 容器进程与上述构建选项，未验证多线程、`-O2`、其他内核/容器安全策略或其他 GDB 版本。

## 系统调用捕获点：catch syscall 入口与返回实验（GDB-032）

`src/catch_syscall_probe.c` 提供 `write`（一次显式 `write(1, ...)` 加前后纯算术）、`two`（连续两次 `write`）、`quiet`（阴性对照：不调用 `printf`，避免 stdio 缓冲刷新触发 `write`）三个模式，固定 `-g -O0 -std=c11 -Wall -Wextra -fno-omit-frame-pointer`。

在本目录执行：

```bash
bash scripts/run-gdb032-catch-syscall.sh
```

使用本地 `geek-eda:xv6` 镜像时：

```bash
docker run --rm --platform linux/amd64 --cap-add=SYS_PTRACE \
  -v "$PWD:/work/gdb-lab" -w /work/gdb-lab \
  geek-eda:xv6 \
  bash scripts/run-gdb032-catch-syscall.sh
```

脚本覆盖 7 个场景：`catch syscall write` 与数字写法 `catch syscall 1` 都回显 `Catchpoint 1 (syscall 'write' [1])`，`info breakpoints` 的 `Type` 为 `catchpoint`、`What` 为 `syscall "write"`；入口停在 libc 的 `write ()`，停止消息是 `call to syscall write`，`$orig_rax = 0x1`（x86-64 write 系统调用号）、`$rax = -38`（-ENOSYS 哨兵），`bt` 回到 `main` 第 33 行；`continue` 后在同址收到 `returned from syscall write`，`$rax = 0x14`（20 字节）；`two` 模式两次显式写入各得入口/返回配对，返回值分别为 `0x14` 与 `0x15`，加上 `printf` 刷新触发的一次写入，命中总计 6 次；`quiet` 模式零命中；`catch syscall nosuchsyscall_xyz` 报 `Unknown syscall name`，`catch syscall file` 在该版本报 `Unknown syscall name 'file'`（无命名分组表）；`disable 1` 后程序不停止而正常输出。38 项断言全部通过时输出 `ALL_CATCH_SYSCALL_ASSERTIONS checks=38 failures=0`，完整日志见 `results/2026-12-29-catch-syscall.log`。结论仅限 GDB 15.1 / gcc 13.3.0 / glibc 2.39 / x86-64 容器内单线程进程与 `-O0` 选项。

## 进程诞生捕获点：catch fork / vfork / exec 实验（GDB-033）

`src/catch_fork_exec_probe.c` 提供 `fork`、`vfork`、`exec`（fork 后子进程 `execl("/bin/sh", ...)`）、`quiet`（阴性对照）四个模式，固定 `-g -O0 -std=c11 -D_GNU_SOURCE -Wall -Wextra -fno-omit-frame-pointer`（脚本内实际使用系统头文件默认特性宏，命令见脚本头）。

在本目录执行：

```bash
bash scripts/run-gdb033-catch-fork-exec.sh
```

使用本地 `geek-eda:xv6` 镜像时：

```bash
docker run --rm --platform linux/amd64 --cap-add=SYS_PTRACE \
  -v "$PWD:/work/gdb-lab" -w /work/gdb-lab \
  geek-eda:xv6 \
  bash scripts/run-gdb033-catch-fork-exec.sh
```

脚本覆盖 8 个场景：默认 `follow-fork-mode` 为 `parent`、`detach-on-fork` 为 `on`；`catch fork` 停在 libc `_Fork ()`，消息为 `forked process <pid>`，`bt` 经 `fork ()` 回到 `main` 第 35 行，`finish` 返回后父进程 `$rax` 等于子进程 PID，`continue` 打印 `[Detaching after fork from child process ...]` 并命中计数 1；`set follow-fork-mode child` 时打印 `[Attaching after ... fork to child process ...]` 并跟踪子进程；`catch vfork` 停在 libc `vfork ()`，消息 `vforked process <pid>`，`bt` 回到 `main` 第 47 行；`catch exec` 在默认 `detach-on-fork on` 下因子进程被立即 detach 而零命中（阴性对照），设 `set follow-fork-mode child` 后才在子进程命中 `exec'd /usr/bin/dash`、停在 `ld-linux-x86-64.so.2`，并打印 `is executing new program: /usr/bin/dash`；`quiet` 模式三个 catchpoint 均零命中；`catch foobar` 报 `Undefined catch command: "foobar"`。45 项断言全部通过时输出 `ALL_CATCH_FORK_EXEC_ASSERTIONS checks=45 failures=0`，完整日志见 `results/2026-12-29-catch-fork-exec.log`。结论仅限 GDB 15.1 / gcc 13.3.0 / glibc 2.39 / x86-64 容器内单线程进程与 `-O0` 选项，未验证多线程、其他 shell 路径或 `set detach-on-fork off` 的多 inferior 交互。
