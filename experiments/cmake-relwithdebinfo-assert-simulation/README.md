# CMake RelWithDebInfo 与断言可见性实验

**对应教程**：<https://geek-doc.cn/concepts/cpp-perf/cmake-relwithdebinfo-assert-simulation.html>

同一份仿真负载（2 亿次确定性迭代 + 校验和）内放两类检查：标准库 `assert()`（受
`NDEBUG` 控制）与项目级 `SIM_CHECK` 宏（任何构建类型都生效）。用 Debug、Release、
RelWithDebInfo 三种构建类型对比编译参数、仿真吞吐与失败可见性，再给出去掉
`NDEBUG` 的 RelWithDebInfo 变体作为 CI 配置边界。

## 工程结构

```
src/sim.cpp       # 负载 + assert + SIM_CHECK，参数 fail 注入不变量违例
CMakeLists.txt    # 单源可执行，构建类型由外部 CMAKE_BUILD_TYPE 决定
run.sh            # S1–S4 全场景脚本，输出写 run1.log
run1.log          # 最近一次完整运行的原始输出
```

## 复现

依赖：CMake ≥ 3.20、Ninja、支持 C++17 的编译器，macOS 与 Linux 均可。

```bash
bash run.sh
grep -n "=====" run1.log
```

## 实测结果（macOS，Apple clang 21.0.0 / CMake 4.4.4 / Ninja 1.13.2）

### 编译参数（取自各构建树 compile_commands.json）

| 构建类型 | 实际参数 | NDEBUG | assert 生效 |
|---|---|---|---|
| Debug | `-g` | 未定义 | 是 |
| Release | `-O3 -DNDEBUG` | 定义 | 否 |
| RelWithDebInfo | `-O2 -g -DNDEBUG` | 定义 | 否 |
| 自定义 RelWithDebInfo（覆盖 flags） | `-O2 -g` | 未定义 | 是 |

### 仿真吞吐（2 亿次迭代）

| 构建类型 | 耗时 (s) | 吞吐 (Miter/s) |
|---|---:|---:|
| Debug | 0.7977 | 250.73 |
| Release | 0.3348 | 597.45 |
| RelWithDebInfo | 0.3361 | 594.97 |
| 自定义 RelWithDebInfo（无 NDEBUG） | 0.3359 | 595.42 |

RelWithDebInfo 与 Release 吞吐基本一致（差异 <0.5%），调试信息的代价主要在体积而非
速度；Debug 因 `-O0` 慢约 2.4 倍。

### 注入失败时谁能拦住（`sim fail`，退出码均为 134/SIGABRT）

| 构建类型 | 实际触发的检查 | 现场信息 |
|---|---|---|
| Debug | 标准 `assert()` | `Assertion failed: ... sim.cpp:42` |
| Release | `SIM_CHECK` | assert 被整体编译掉，只剩项目检查 |
| RelWithDebInfo | `SIM_CHECK` | 同上——带调试信息不等于带断言 |
| 自定义 RelWithDebInfo（无 NDEBUG） | 标准 `assert()` 恢复 | 同时保留 `-O2 -g` 与断言 |

## 结论与 CI 边界

1. CMake 的 RelWithDebInfo 默认 flags 是 `-O2 -g -DNDEBUG`：断言与 Release 一样被
   编译掉，指望「带调试信息的构建自然保留 assert」是常见误判。
2. 仿真回归需要在优化构建里保留断言时，覆盖
   `CMAKE_CXX_FLAGS_RELWITHDEBINFO="-O2 -g"`（去掉 `-DNDEBUG`）即可，吞吐不受影响。
3. 真正不能妥协的不变量应放进项目级检查宏（如本实验的 `SIM_CHECK`），不把诊断
   能力押在 `NDEBUG` 的开关状态上；`assert()` 适合表达「绝不可能发生」的契约。
4. 失败复现需要符号时再用 RelWithDebInfo 重新构建同一版本，而不是把它当成
   Debug 的提速替代品。
