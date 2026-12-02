# Verilator 生成文件陈旧依赖实验（--MMD depfile 与 CMake/Ninja）

**对应教程**：<https://geek-doc.cn/eda/flow/verilator-generated-deps-stale-header.html>

用一个带 DPI-C 调用、并通过 `` `include `` 引入参数头 `params.svh` 的 SystemVerilog
设计，演示在手写 CMake 自定义命令集成 Verilator 时，为什么必须把 `--MMD` 产出的
depfile 交给 Ninja，以及生成目录里的文件应该如何被声明和对待。

## 工程结构

```
rtl/
  dut.sv          # 顶层，import DPI-C 函数并 `include "params.svh"
  params.svh      # 仅通过 include 到达的参数头（EXTRA_BIAS）
cpp/dpi_impl.cpp  # DPI-C 实现，include 生成的 Vdut__Dpi.h
sim/sim_main.cpp  # C++ 时钟驱动测试台（--no-timing 流程）
CMakeLists.txt    # 自定义生成命令 + stamp + BYPRODUCTS + 可选 DEPFILE
run.sh            # 五个场景的完整复现脚本，日志写 run1.log
run1.log          # 最近一次完整运行的原始输出
```

## 复现

依赖：Verilator 5.x、CMake ≥ 3.20、Ninja、支持 C++17 的编译器，macOS 与 Linux 均可。

```bash
bash run.sh          # 顺序执行 S1–S5，结束后自动还原 RTL
grep -n "=====" run1.log
```

## 五个场景与实测结论（macOS，Verilator 5.054 / CMake 4.4.4 / Ninja 1.13.2）

| 场景 | 操作 | 实测现象 |
|---|---|---|
| S1 | 干净构建（`-DUSE_DEPFILE=ON`） | depfile `Vdut__ver.d` 同时列出 `dut.sv` 与 `params.svh`，仿真输出 11/22/33/44 |
| S2 | 把 `EXTRA_BIAS` 改成 100 | Ninja 重新执行 Verilator 生成并全链重编，输出变为 111/122/133/144 |
| S3 | 无 depfile 构建（`-DUSE_DEPFILE=OFF`），把 bias 改成 200 | `ninja: no work to do.`，仿真仍是旧值 11/22/33/44——生成模型已陈旧；删掉 stamp 强制重新生成后才出现 211/222/233/244 |
| S4a | 删除生成头 `Vdut__Dpi.h` 后构建 | 因生成文件被声明为 `BYPRODUCTS`，Ninja 自动重新生成，构建 rc=0 |
| S4b | 往生成头里手写标记后触碰 RTL | 重新生成静默覆盖手改内容，标记计数归零 |
| S5 | 向 RTL 注入语法错误 | 失败停在生成步骤（rc=1），不会产出链接通过但行为错误的二进制 |

## 关键教训

1. `DEPENDS` 只覆盖显式列出的顶层源文件；经 `` `include `` 到达的文件必须靠
   `--MMD` depfile 才能进入 Ninja 的依赖图，否则改头文件不会触发重新生成，
   仿真在无人察觉的情况下链接陈旧模型（S3）。
2. 生成文件要作为 `BYPRODUCTS` 显式声明：误删后构建可以自愈（S4a）；
   但生成目录永远不是手改的地方，任何手写内容都会在下一次生成时被覆盖（S4b）。
3. Verilator 5.054 对一个顶层会拆出多个 C++ 源（`Vdut.cpp`、`Vdut__Dpi.cpp`、
   `Vdut___024root*.cpp`、`Vdut__Syms__Slow.cpp`），工程里按确定性文件名全部列入，
   避免 configure 期 glob 为空导致首次干净构建缺源。
4. 运行时支持除 `verilated.cpp` 外还需要 `verilated_threads.cpp`，测试台需自行
   提供 `sc_time_stamp()`。
