# C 泛型与 C++ 模板：三种栈实现对照

**对应教程**：https://geek-doc.cn/data-structures/intermediate/ds-generic-c-macro-vs-cpp-template.html

同一个动态数组栈，分别用 C 宏生成具体类型函数、`void*` 加复制回调、C++ 类模板实现。实验比较类型检查、目标文件与文本段大小、单类型/三类型构建，以及相同操作序列下的运行耗时。`void*` 实现没有按类型数量条件编译，两种尺寸场景都包含三个复制回调。

## 快速复现

环境：Linux，GCC/G++ 13.3.0，GNU Make 4.3，Python 3 标准库。

```bash
make -j4 all
make test
bash scripts/type-safety.sh
python3 scripts/collect_sizes.py
```

完整性能实验会清理并重建四个场景，执行 3 个进程块，每块每个实现测量 7 轮，每轮 100 万次操作：

```bash
bash scripts/run-all.sh 2>&1 | tee results/benchmark.log
bash scripts/overview.sh results/benchmark.log > results/overview.log
```

仅做内存和未定义行为检查：

```bash
bash scripts/sanitize.sh
```

Docker Desktop 中可将本目录挂载到 `/work`，使用带 GCC 13 的 Ubuntu 24.04 镜像：

```bash
docker run --rm -v "$PWD:/work" -w /work IMAGE \
  bash -lc 'bash scripts/run-all.sh'
```

## 三种实现的共同约定

- 初始容量 8，容量不足时翻倍，分配失败返回 0。
- 空栈弹出返回 0；`pop` 将栈顶值写到调用者提供的输出位置。
- `uint64_t`、`uint32_t` 和 24 字节的 `BigValue` 使用同一组正确性测试。
- 测试覆盖空栈、空弹出、0/1/最高位/`UINT64_MAX` 等边界值、第 9 项触发扩容、4096 项 LIFO，以及 20,000 步与 `std::vector` 参考模型对照的随机操作。
- 性能测试只计 `uint64_t`，计时前预填 1024 项；固定生成 100 万个 push/pop 操作，深度限制在 512–4096。计时区包含本轮操作及其中可能发生的扩容。
- 每轮校验弹出值的 checksum 和最终深度。正式记录的 checksum 为 `6724615775e08e6c`，最终深度为 `1696`。

主对照的三种实现都放在独立翻译单元中，基准程序只包含声明和薄适配层，避免模板定义直接进入调用方并被单独内联。`lto-single` 和 `lto-multi` 对编译与链接统一追加 `-flto`，是另一组优化场景。

## 性能结果

单位为 ns/op。每个中位数来自 3 个进程块 × 每块 7 轮，共 21 个样本；比值以同场景宏实现的总体中位数为 1。

| 场景 | 实现 | 最小 | 中位数 | 最大 | CV | 中位数比值 |
|---|---|---:|---:|---:|---:|---:|
| single，无 LTO | macro | 7.105 | 8.276 | 9.654 | 8.73% | 1.000 |
| single，无 LTO | void | 7.909 | 9.219 | 10.884 | 9.17% | 1.114 |
| single，无 LTO | template | 7.036 | 8.646 | 9.844 | 9.26% | 1.045 |
| multi，无 LTO | macro | 7.019 | 8.196 | 10.073 | 11.02% | 1.000 |
| multi，无 LTO | void | 7.888 | 8.911 | 10.972 | 10.29% | 1.087 |
| multi，无 LTO | template | 6.952 | 8.208 | 13.274 | 16.98% | 1.001 |
| lto-single | macro | 5.300 | 6.114 | 6.770 | 7.55% | 1.000 |
| lto-single | void | 7.899 | 9.146 | 10.798 | 8.16% | 1.496 |
| lto-single | template | 6.083 | 7.238 | 8.525 | 11.62% | 1.184 |
| lto-multi | macro | 5.482 | 6.746 | 7.611 | 8.30% | 1.000 |
| lto-multi | void | 7.533 | 9.086 | 10.365 | 8.04% | 1.347 |
| lto-multi | template | 6.001 | 7.177 | 10.372 | 12.66% | 1.064 |

`paired-ratios.csv` 还给出每个进程块内“实现中位数 / 宏中位数”的比值。无 LTO 三类型模板的逐块比值范围为 0.896–1.246，方向并不稳定；LTO 两组中模板和 void 的逐块比值均大于 1。

这些数字只描述当前实现和测量环境。C 版本使用 `realloc`，C++ 版本使用 `std::allocator`，扩容时还会移动并销毁旧元素；二者不是同一个分配器。实验没有隔离 CPU、采集 PMU 或统计指令数，不能把全部耗时差异归因于宏、类型擦除或模板本身，也不能外推成普遍排名。

## 尺寸结果

以下为无 LTO 的实现目标文件。`text_bytes` 是 `.text` 与 `.text.*` 之和，避免漏掉模板函数所在的分节。

| 场景 | 实现 | 文件字节 | `.text + .text.*` 字节 | 文本符号字节 / 数量 |
|---|---|---:|---:|---:|
| single | macro | 2088 | 313 | 275 / 5 |
| single | void | 2496 | 436 | 371 / 8 |
| single | template | 5152 | 437 | 437 / 6 |
| multi | macro | 3808 | 1017 | 882 / 15 |
| multi | void | 2496 | 436 | 371 / 8 |
| multi | template | 11400 | 1370 | 1370 / 18 |

宏和模板的 `single` 只生成 u64 对应代码；`void_stack.c` 没有使用 `STACK_TYPE_COUNT`，所以 `single` 与 `multi` 的 `void` 目标文件都包含 u64、u32、big 三个复制函数。436 字节在两种场景中不变，只能说明该编译变量没有改变这个目标文件，不能说明复制回调与类型数量无关。

三类型中的 `uint32_t` 和 24 字节 `BigValue` 并不相同，因此 704 字节的宏文本增量和 933 字节的模板文本增量都不是“每增加一种类型”的固定成本。目标文件大小还包含符号表、重定位信息等；stripped 可执行文件大小包含 ELF 节区和其他运行时内容，不能直接当作泛型机制生成的代码量。

## 类型检查实验

- `src/type_safety_macro.c` 把 `const char *` 传给 `u64_stack_push`，GCC 因指针转整数及 `-Werror` 拒绝。
- `src/type_safety_template.cpp` 把同一指针传给 `TemplateStack<uint64_t>`，G++ 拒绝从 `const char *` 转换为 `uint64_t`。
- `src/type_safety_void.c` 把字符指针变量的地址传给 `void_stack_push`，C 编译接受。这里只能确认对象地址可传入，不能证明它与初始化时选择的元素大小、复制函数相匹配。

完整诊断保存在 `results/type-safety-*.log`。

## 测量环境与限制

正式运行开始于 2026-12-18T12:08:36Z，结束于同一次 `run-all.sh` 执行。环境为 Docker Desktop 中的 Ubuntu 24.04、x86_64、内核 `6.5.11-linuxkit`，可见 12 个 CPU，cgroup 的 CPU 与内存上限均为 `max`，运行前负载为 1.08、1.42、1.46。容器没有 `perf`，未做 CPU 绑核，也未关闭宿主机其他负载；未采集 CPU 型号、频率、睿频或调频状态，不能排除频率变化的影响。

`clock_getres(CLOCK_MONOTONIC)` 报告 1 ns，但这不是单次栈操作的计时分辨率。每轮测量 100 万次操作，再计算平均 ns/op；离散系数用于描述本轮样本波动，不是置信区间。

## 文件说明

- `src/macro_stack.*`：宏声明与定义生成的具体类型栈。
- `src/void_stack.*`：类型擦除栈及三种复制函数。
- `src/template_stack.hpp`、`src/template_stack_impl.hpp`、`src/template_stack.cpp`：类模板、成员定义和显式实例化。
- `src/adapters.hpp`：供同一测试和基准程序使用的薄适配层。
- `src/test_main.cpp`、`src/benchmark.cpp`：正确性测试与固定负载基准。
- `results/raw/`：36 份逐轮 CSV，共 252 条正式记录。
- `results/summary.csv`、`block-summary.csv`、`paired-ratios.csv`：总体、分块和配对比值统计。
- `results/sizes.csv`、`sizes.log`、`symbols/`：文件、文本节和符号尺寸。
- `results/benchmark.log`、`overview.log`、`sanitizers.log`：完整运行记录、摘要和检查记录。
- `results/checksums.sha256`：原始 CSV 与汇总文件的 SHA-256。

`build/` 只是本地编译产物目录，不纳入版本控制。
