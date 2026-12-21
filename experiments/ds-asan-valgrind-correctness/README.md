# ASan 与 Valgrind 验证动态数组

**对应教程**：https://geek-doc.cn/data-structures/intermediate/ds-asan-valgrind-correctness.html（文章上线后可访问）

用同一个 C11 动态数组观察堆越界、释放后使用（use-after-free，UAF）和内存泄漏。程序先完成同一组 200 万次尾部追加与 200 万次按下标读取，再进入指定故障分支；AddressSanitizer（ASan，地址消毒器）与 Valgrind Memcheck 独立构建、独立运行，随后分别执行修复路径并复跑。

## 环境与依赖

本次实测环境为 Ubuntu 24.04.5 LTS、x86_64、GCC 13.3.0、GNU Make 4.3、Python 3.12.3、Valgrind 3.22.0。检测与性能实验只使用 C 编译器、`make`、Python 3、bash 和 Valgrind，不需要下载额外数据集。

Debian/Ubuntu 安装依赖：

```bash
sudo apt-get update
sudo apt-get install -y --no-install-recommends \
  gcc make python3 valgrind
```

## 快速复现

```bash
make clean
make -j4 all
make test
make valgrind-test
```

`make test` 包含 native 基础测试，以及 ASan + UndefinedBehaviorSanitizer（UBSan，未定义行为消毒器）构建的测试。性能构建只启用 ASan，不混入 UBSan。`make valgrind-test` 用 Memcheck 检查同一份 native 测试程序，并要求零错误。

单独观察一个故障：

```bash
# native：没有专门的内存检查时，可能表面正常，也可能直接崩溃
./build/array_native fault 1000 overflow

# ASan：独立的插桩二进制
ASAN_OPTIONS=detect_leaks=1:halt_on_error=1 \
  ./build/array_asan fault 1000 uaf

# Memcheck：直接运行 native 二进制，不需要重新编译
valgrind --tool=memcheck --leak-check=full \
  --show-leak-kinds=definite,possible \
  --errors-for-leak-kinds=definite,possible \
  --error-exitcode=99 \
  ./build/array_native fault 1000 leak
```

`fault` 的第三个参数支持：

- `none`：正常释放；
- `overflow`：在 `data[cap]` 写入并读回 8 字节；
- `uaf`：释放 `data` 后读取旧指针；
- `leak`：丢失唯一的 `data` 指针且不释放；
- `fixed-overflow`：通过 `array_push` 写入，遵守长度与容量边界；
- `fixed-uaf`：先读取，再释放；
- `fixed-leak`：在指针仍有效时调用 `array_free`。

## 完整实验

```bash
bash scripts/run-all.sh 2>&1 | tee results/run1.log
```

默认规模为 `N=2000000`，预热一次后运行 7 轮。可以通过环境变量调整规模和轮数，轮数不能少于 5，规模上限为 5000000：

```bash
WORKLOAD_N=100000 ROUNDS=5 bash scripts/run-all.sh
```

脚本依次执行：

1. 输出系统、编译器、ASan 运行库、glibc 和 Valgrind 版本；
2. 严格编译 native、ASan、release 和测试二进制；
3. 运行 native、ASan+UBSan 与 Memcheck 基础测试；
4. 对正常路径、三类故障和三个修复路径分别运行 native、ASan、Memcheck；
5. 检查故障标记、退出码、修复后的错误摘要与工作负载校验和；
6. 对 native、ASan、Memcheck 做同负载预热和 7 轮计时，写出 CSV。

任一检测或修复断言失败，脚本都会以非零状态退出；全部完成时输出 `ALL_EXPERIMENT_CHECKS_PASSED`。

## 计时口径

- 每轮重新创建数组，初始容量为 8，容量不足时翻倍；正式区间包含 n 次 push 中的扩容、复制，以及随后 n 次 get 和 XOR 校验。
- `CLOCK_MONOTONIC` 在工作负载完成后立即读取，**不包含最终 `array_free`，也不包含进程退出和 LSan 泄漏扫描**。
- Python 外层另记整进程墙钟，包含进程启动、运行时初始化、最终释放、退出扫描和输出处理；两种口径分别列在 `summary.csv`。
- `median_ns_per_op` 是中位工作负载纳秒数除以 `2n`，用于归一化比较，不代表每一次 push 或 get 的独立耗时。
- `workload_ratio` 和 `wall_ratio` 都是“本工具中位数 / native 中位数”，不是逐轮比值的中位数。
- 三种工具按 native、ASan、Valgrind 的顺序逐轮交替运行，不删除离群值。

## 本次结果

2026-12-21，n=2000000、7 轮。最终数组长度为 2000000，容量为 2097152，数据块为 16777216 字节；三种工具的工作负载校验和均为 `ad876cc81d4d1500`。

| 工具 | 工作负载中位 | 7 轮范围 | 工作负载慢化 | 整进程墙钟中位 | 墙钟慢化 |
|---|---:|---:|---:|---:|---:|
| native | 20.647 ms | 15.647–28.000 ms | 1.000× | 25.019 ms | 1.000× |
| ASan | 30.122 ms | 27.279–32.420 ms | 1.459× | 43.108 ms | 1.723× |
| Valgrind Memcheck | 1560.669 ms | 1241.316–1953.660 ms | 75.589× | 2390.666 ms | 95.554× |

这里的倍数只适用于本次环境和负载。实验在共享 Docker Desktop 中进行，未绑核、未独占宿主机，也没有采集性能监控单元（PMU）、CPU 频率或缓存事件；Valgrind 各轮范围较宽，不能把中位数当成固定常数。操作组合、分配次数、调试信息、编译器版本和容器虚拟化都会改变开销。

检测矩阵中：

- ASan 分别报告 `heap-buffer-overflow`、`heap-use-after-free`、`Direct leak`；
- Memcheck 分别报告 `Invalid write/read of size 8`、释放后无效读取，以及 16777216 字节的 `possibly lost`；
- 本次泄漏在 Memcheck 中不是 `definitely lost`。脚本把 definite 和 possible 都纳入展示与错误退出条件，因此该用例返回 99。`possibly lost` 不等于“可能没有泄漏”，不能靠调整泄漏分类把问题忽略；
- 三个修复路径在 ASan 下均为 rc=0，在 Memcheck 下均为 `ERROR SUMMARY: 0 errors`，工作负载校验和保持一致。

## 文件

- `src/array.c`、`src/array.h`：动态数组、扩容、分配大小溢出检查和释放。
- `src/faults.c`、`src/faults.h`：三类故障与三个修复分支。
- `src/main.c`：确定性输入、校验和、故障入口和计时。
- `src/test_array.c`：基础行为、溢出保护、pop 和释放后状态测试。
- `scripts/run-all.sh`：环境记录、构建、基线检查和完整实验入口。
- `scripts/run_experiment.py`：检测矩阵、修复断言、预热、逐轮计时和 CSV 汇总。
- `results/detection/`：每个工具、每种模式的原始报告。
- `results/detection.csv`：返回码、检测标记、源码位置和首条报告。
- `results/benchmark.csv`：逐轮工作负载与整进程计时。
- `results/summary.csv`：中位数、范围、归一化耗时和慢化倍数。
- `results/run1.log`：本次完整终端记录。
