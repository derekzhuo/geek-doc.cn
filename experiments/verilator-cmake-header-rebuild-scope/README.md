# Verilator CMake 增量编译的重编范围实验

**对应教程**：<https://geek-doc.cn/concepts/cpp-perf/verilator-cmake-header-rebuild-scope.html>

用一个共享 SystemVerilog package、两个互斥顶层（top_a / top_b）和 Verilator 官方
CMake 集成（`find_package(verilator)` + `verilate()`），验证 RTL 改动后 Ninja 如何
依据依赖图决定哪些生成 C++ 必须重编，而不是每次都全量清理。

## 工程结构

```
rtl/
  shared_pkg.sv   # 两个顶层共同 import 的 package（类型 + pkg_add 函数）
  mod_a.sv        # 仅 top_a 例化的私有叶子模块
  mod_b.sv        # 仅 top_b 例化的私有叶子模块
  top_a.sv        # 顶层 A
  top_b.sv        # 顶层 B
sim/sim_main.cpp  # 两个可执行文件共用的确定性测试台（宏选择头文件）
CMakeLists.txt    # Ninja 生成器，两个 verilate() 目标
run.sh            # 全量/空跑/三组改动的完整测量脚本
show-summary.sh   # 汇总 results.txt 与 explain 证据
```

## 复现

依赖：Verilator 5.x（自带 verilator-config.cmake）、CMake ≥ 3.20、Ninja、支持 C++17
的编译器。macOS 与 Linux 均可。

```bash
bash run.sh           # 全量重建 3 轮 + 空跑 5 轮 + 三组改动各 5 轮
cat results.txt       # 结构化测量结果
```

三组改动都是行为保持的，每轮结束后两个仿真打印的 checksum 必须不变：

1. **包函数改动**：`shared_pkg.sv` 里 `pkg_add` 的交换律操作数互换，两个顶层都受影响；
2. **私有模块改动**：`mod_a.sv` 内部寄存器改名 `acc` ↔ `accum`，只影响 top_a；
3. **顶层注释改动**：`top_a.sv` 增删一行注释，生成 C++ 内容逐字节不变。

## 实测结果（macOS，Verilator 5.054，2026-12-02）

| 动作 | 墙钟耗时中位数 | 生成边 | C++ 编译边 | 链接边 | 生成文件内容变化 |
|---|---:|---:|---:|---:|---:|
| 全量清理重建（配置+构建） | 6593 + 7865 ms | 4 | 16 | 2 | 全部首次生成 |
| 包函数改动 | 2518 ms | 2 | 12 | 2 | 每轮 1 个文件 |
| 私有模块改名 | 2023 ms | 1 | 6 | 1 | 每轮 3 个文件 |
| 顶层注释改动 | 2273 ms | 1 | 6 | 1 | 0 |
| 无改动空跑 | 47 ms | 0 | 0 | 0 | 0 |

两个仿真在全部 15 个增量轮次后都稳定打印 `checksum=0x2b98c29`（sim_a）与
`checksum=0x2c85433`（sim_b）。

## 边界说明

- `ninja -t clean` 会删掉 Verilator 生成的 `.cmake` 文件，导致后续构建在
  `copy_if_different` 步骤失败；可靠的重置方式是 `rm -rf build` 后重新配置，
  `run.sh` 即采用这一方式。
- 注释改动仍触发 8 条构建边：Verilator 自定义命令的输出按 mtime 判定过期，
  即使生成内容逐字节相同，下游 C++ 编译仍会重跑。
- 墙钟时间包含 Ninja 调度、进程启动与文件 IO，受机器负载影响有抖动，应连同
  逐轮样本一起看，不要只取中位数外推。
