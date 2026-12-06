# Verilator 模型在 GCC 与 Clang 下的警告门禁对照

**对应教程**：https://geek-doc.cn/eda/flow/verilator-gcc-clang-warning-gates.html（上线后生效）

## 背景

同一个 Verilator 生成的 C++ 模型，分别用 GCC 与 Clang 编译时，警告并不等价：有些问题在 Verilator elaboration 阶段就被拦下，与 C++ 编译器无关；有些只存在于手写 DPI C++ 代码里，两个编译器的诊断文本不同，但警告类别一致。本实验固定同一份 RTL 语义，注入三类问题，记录两个编译器同版本档下的诊断文本、警告选项与退出码，再用最小修复验证警告消失。

三类问题：

1. 未使用信号：输入端口 `strobe_in` 在模块内从未被读取，Verilator 报 `UNUSEDSIGNAL`。
2. 位宽截断：16 位 `wide_data` 直接赋给 8 位 `narrow_data`，Verilator 报 `WIDTHTRUNC`。
3. DPI 有符号/无符号转换：SV `byte`（有符号）经 DPI 边界传入 C++ 的 `unsigned char`，隐式改变符号性，两个 C++ 编译器都在 `-Wsign-conversion` 下报警。

## 目录说明

- `rtl/broken/warn_demo.sv`：问题注入版，注释标出问题①与问题②。
- `rtl/fixed/warn_demo.sv`：最小修复版，注释逐条对照 broken 说明改动。
- `rtl/clean/warn_demo.sv`：无问题基线，与 fixed 同语义。
- `dpi/dpi_broken.cpp` / `dpi/dpi_fixed.cpp`：问题③的注入版与显式转换修复版，DPI-C 函数用 `extern "C"` 保持 C 链接。
- `sim/tb.cpp`：最小仿真驱动，六个编译组合都会真实跑一次可执行文件。
- `run.sh`：容器内入口，分层记录诊断、生成矩阵并调用断言。
- `gen-matrix.sh`：从 `stage-logs/` 真实日志提取 `matrix.tsv`，诊断文本不手写。
- `verify.sh`：46 条机械断言，末行输出 `VERIFY ALL-OK`。
- `Makefile`：`make run` / `make verify` / `make clean`。
- `stage-logs/`：分层原始日志（环境块、lint、DPI 严格编译、-Werror 门禁、模型构建与仿真）。
- `matrix.tsv`：issue 类别 × 两层诊断 × 两个编译器的诊断矩阵。
- `run1.log`：整条流水线的完整回放记录。
- `strict-global-demo.sh`：对照实验，把严格警告集全局灌给 Verilator 生成模型，统计框架头噪声规模。
- `strict-global/`：对照实验两个编译器的诊断节选（命令头、框架头警告样本与计数尾行）；完整输出由 `strict-global-demo.sh` 重新生成。

## 两层诊断与一个工程取舍

- 层 1 用 `verilator --lint-only -Wall` 单独记录 elaboration 诊断，这一层与 GCC/Clang 无关。
- 层 2 把手写 DPI 单元单独用 `-std=gnu++17 -Wall -Wextra -Wsign-conversion` 编成 `.o`，再作为预编译对象交给 Verilator 链接。把严格选项全局灌给 Verilator 生成模型的对照实验由 `strict-global-demo.sh` 复现：对 clean 变体生成的全部 C++ 翻译单元统一加严格选项，框架头文件（`verilated.h`、`verilated_funcs.h` 等）在 g++ 下产生 1523 条、clang++ 下产生 1427 条警告（诊断节选与计数见 `strict-global/`），手写代码里那一条真正的符号转换被淹没；因此严格门禁只对手写 TU 生效，生成模型沿用 Verilator 自带的精选警告集。代码生成步骤加 `-Wno-fatal`，保证层 1 已记录的 RTL 警告不会阻断层 2 的 C++ 诊断采集。
- 对问题③额外跑一次 `-Werror` 门禁编译，验证同一警告在 CI 中可以升级为非零退出。

## 一条命令复现

镜像内没有 Clang，`run.sh` 检测到 `clang++` 缺失时会自动执行一次 `apt-get install clang`，因此容器需要联网并以 root 运行；容器 `--rm` 退出后安装不持久化，也不修改镜像。

```bash
docker run --rm -v "$PWD":/work -w /work \
  -e IMAGE_NAME=geek-eda:ccache geek-eda:ccache bash run.sh
```

跑完查看 `matrix.tsv` 与 `stage-logs/`，断言全过时末行为 `VERIFY ALL-OK`。单独重放断言用 `docker run --rm -v "$PWD":/work -w /work geek-eda:ccache bash verify.sh`。

框架头噪声对照实验单独跑：

```bash
docker run --rm -v "$PWD":/work -w /work geek-eda:ccache bash strict-global-demo.sh
```

脚本对 clean 变体的全部生成翻译单元统一施加 `-Wall -Wextra -Wsign-conversion`，逐编译器把完整诊断写入 `strict-global/`，末行计数即正文引用的 g++ 1523 条、clang++ 1427 条。

## 实测结果摘要

- 环境：Verilator 5.020、g++ 13.3.0、Ubuntu clang 18.1.3（同代工具链）、Ubuntu 24.04。
- 问题①②只出现在 Verilator 层：broken 的 lint 非零退出并命中 `UNUSEDSIGNAL`、`WIDTHTRUNC`；fixed/clean 的 lint 零警告零退出。
- 问题③对两个 C++ 编译器都命中 `-Wsign-conversion`，普通严格编译退出码为 0（警告不致命），加 `-Werror` 后两者均非零退出；fixed/clean 的 DPI 编译零警告。
- 六个「变体 × 编译器」组合的模型构建与仿真全部退出码 0，且模型构建日志无 C++ 编译器警告。
- 完整诊断文本与退出码以 `matrix.tsv` 和 `stage-logs/` 为准。

## 已知边界

- Clang 依赖容器内联网 apt 引导，离线环境只能复现 GCC 一侧。
- 覆盖的是 Ubuntu 仓库的 Clang 18，不覆盖 macOS 自带 Apple Clang（版本号、默认警告集与诊断文本都不同）。
- Verilator 警告 ID（如 `WIDTHTRUNC`、`UNUSEDSIGNAL`）与 5.020 版本绑定，大版本升级后需要重新核对。
- 严格警告只作用于手写 DPI 单元；若团队选择全局严格选项，需要自行维护框架头文件的抑制清单。
