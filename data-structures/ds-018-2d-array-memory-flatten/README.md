# DS-018：二维数组内存展平实测——行主序单块、指针数组与静态二维数组

**对应教程**：https://geek-doc.cn/data-structures/intermediate/ds-2d-array-memory-flatten.html（上线后生效）

同一张 `rows x cols` 的 `uint64_t` 矩阵用六种布局存：行主序单块 `flat_row`、列主序单块 `flat_col`（顺序对照）、静态二维数组 `static2d`（BSS，0 次堆分配）、逐行 `new` 的指针数组 `ptr_inorder`、整块池 + 指针数组 `ptr_pool`、按固定排列乱序申请各行的 `ptr_shuffled`。在 6 种形状（2 MiB / 32 MiB / 128 MiB）上分别做行优先与列优先遍历，记录中位耗时、每元素纳秒、有效带宽、堆分配次数与字节数、相邻行地址步长，并用编译期常量步长探针区分「静态数组列优先更快」到底是不是代码生成造成的。

## 目录

```text
src/matrix_common.hpp            六种布局的遍历函数、闭式校验和、子矩阵 ld 视图
src/alloc_counter.hpp            堆分配计数接口（calls / bytes / frees）
src/alloc_counter.cpp            替换全局 operator new / delete 的计数钩子
src/test_2d.cpp                  5 组 122 条断言（布局一致性、静态数组、ld 视图、签名与分配计数）
src/bench_2d.cpp                 基准程序、六种静态数组、分配/地址探针、CODEGEN 探针与签名探针
Makefile                         手工构建入口
run.sh                           构建、测试、基准与 ASan/UBSan 检查，整段写入 results/run1.log
results/native.log                普通构建的测试输出
results/bench.log                普通构建的基准输出
results/sanitize.log             ASan/UBSan 构建的测试输出
results/run1.log                 本次完整控制台记录（200 行）
plot_ds_2d_array_memory_flatten.py   读取 results/run1.log 生成对比图的脚本
```

## 快速复现

Linux 上准备 G++ 13 左右、Bash 与 make。直接跑完整流程：

```bash
bash run.sh
```

分步执行：

```bash
make test       # 5 组断言测试（普通构建）
make bench      # 6 形状 x 6 布局 x 2 遍历顺序 = 72 组合
make sanitize   # 同一组测试在 ASan/UBSan 下运行
make clean      # 删除 build/
```

本次使用 `geek-eda:xv6` 容器中的 G++ 13.3.0（glibc 2.39）。若本机已有该镜像：

```bash
docker run --rm --platform linux/amd64 \
  -v "$PWD:/work" -w /work geek-eda:xv6 \
  bash run.sh
```

镜像不是复现前提。编译选项统一为 `-std=c++17 -O2 -Wall -Wextra -Werror -Wpedantic`；消毒器构建另加 `-g -fno-omit-frame-pointer -fsanitize=address,undefined`，运行时开启 LeakSanitizer 并在首个错误处停止。

## 布局与遍历函数

- `flat_row`：单块 `new elem_t[R * C]`，元素 `(r, c)` 位于 `p[r * C + c]`；遍历时把行首偏移 `r * C` 交给内层循环。
- `flat_col`：单块 `new elem_t[R * C]`，元素 `(r, c)` 位于 `p[c * R + r]`，仅作存储顺序对照。
- `static2d`：全局 `elem_t g_static_RxC[R][C]`（静态存储区/BSS，不产生堆分配）；遍历函数以 `const T (&a)[R][C]` 接收，`R`、`C` 是编译期常量。
- `ptr_inorder`：先 `new elem_t*[R]`，再按行号 0..R-1 逐行 `new elem_t[C]`，行与行逻辑连续但物理地址有分配器开销。
- `ptr_pool`：`new elem_t[R * C]` 整块池 + `new elem_t*[R]` 指针数组，行步长等于行宽。
- `ptr_shuffled`：同样 `R + 1` 次分配，但按固定种子洗牌后的排列依次申请各行，`rows[r]` 仍指向逻辑第 r 行，因此同一套 `sum_ptr_rows_row/col` 可直接使用。
- 六种布局的行优先/列优先遍历分别实现为 `sum_*_row` 与 `sum_*_col` 两组独立函数；元素值 `(r, c) -> r * 1315423911 + c * 2654435761 + 0x9E3779B97F4A7C15`（按 `uint64_t` 取模）。每个组合都必须命中闭式校验和 `expected_sum(rows, cols)`，否则 `verify=0`。
- 分配计数用全局 `operator new / delete` 替换钩子统计；静态数组由 `static_assert` / `sizeof` 验证体积，不经过堆。`alloc_bytes` 是程序申请的字节数，不含 glibc 分配器为每块额外加上的 16 字节块头（见 `ADDR` 行的 `step_min`）。

## 基准方法与口径

- 每个组合先热身 1 遍并估算重复次数，再计时一组校准到每轮采样约 30 ms（上限 400 遍）；`rounds` 为 7（`4096x4096` 为 5）。所有组合同轮交错测量，奇数轮反向遍历顺序，摊平宿主机抖动与频率变化。
- 取 `rounds` 轮的中位数 `median_ms`；`ns_per_elem = median_ms * 1e6 / elements`；`gbps = bytes / (median_ms * 1e6)`（10^9 字节/秒）。每轮累加校验和，轮末核对 `sum == expected * reps`，不匹配则 `verify=0`。
- `ADDR` 行统计 `rows[r+1] - rows[r]` 的最小值/中位数/最大值（字节），`ascending_steps` 是正向步数，`contiguous_steps` 是恰好等于行宽 `row_bytes` 的步数。
- `CODEGEN` 探针在同一块 `g_static_2048x2048` 上，用同一份数据比较编译期常量步长（`a[r][c]`，C 已知为 2048）与运行期步长（`p[r * cols + c]`，cols 为参数）的列优先遍历。

## 本次实测结果（results/run1.log）

耗时表每格是 `median_ms / ns_per_elem`（毫秒 / 每元素纳秒）：

| 布局 | 遍历顺序 | 512x512 | 2048x2048 | 4096x4096 | 512x8192 | 8192x512 | 65536x64 |
|---|---|---:|---:|---:|---:|---:|---:|
| flat_row | row_major | 0.27 / 1.02 | 5.72 / 1.36 | 21.26 / 1.27 | 6.68 / 1.59 | 6.40 / 1.53 | 5.50 / 1.31 |
| flat_row | column_major | 0.62 / 2.36 | 55.62 / 13.26 | 345.68 / 20.60 | 14.52 / 3.46 | 53.94 / 12.86 | 56.63 / 13.50 |
| static2d | row_major | 0.19 / 0.73 | 5.23 / 1.25 | 18.60 / 1.11 | 5.76 / 1.37 | 6.49 / 1.55 | 5.01 / 1.19 |
| static2d | column_major | 0.27 / 1.04 | 23.02 / 5.49 | 190.31 / 11.34 | 10.20 / 2.43 | 31.70 / 7.56 | 29.94 / 7.14 |
| ptr_inorder | row_major | 0.22 / 0.83 | 5.65 / 1.35 | 26.61 / 1.59 | 5.40 / 1.29 | 6.60 / 1.57 | 7.34 / 1.75 |
| ptr_inorder | column_major | 0.36 / 1.36 | 67.92 / 16.19 | 334.86 / 19.96 | 12.28 / 2.93 | 65.09 / 15.52 | 54.67 / 13.03 |
| ptr_pool | row_major | 0.25 / 0.96 | 5.42 / 1.29 | 22.60 / 1.35 | 5.75 / 1.37 | 4.80 / 1.15 | 4.67 / 1.11 |
| ptr_pool | column_major | 0.59 / 2.25 | 47.80 / 11.40 | 353.21 / 21.05 | 14.21 / 3.39 | 56.85 / 13.55 | 71.00 / 16.93 |
| ptr_shuffled | row_major | 0.21 / 0.78 | 5.51 / 1.31 | 25.42 / 1.52 | 6.08 / 1.45 | 5.98 / 1.42 | 15.23 / 3.63 |
| ptr_shuffled | column_major | 0.44 / 1.68 | 66.70 / 15.90 | 420.39 / 25.06 | 11.31 / 2.70 | 78.91 / 18.81 | 88.12 / 21.01 |
| flat_col | row_major | 0.64 / 2.45 | 55.44 / 13.22 | 398.55 / 23.76 | 53.07 / 12.65 | 16.55 / 3.95 | 14.00 / 3.34 |
| flat_col | column_major | 0.27 / 1.03 | 6.15 / 1.47 | 28.88 / 1.72 | 6.38 / 1.52 | 6.14 / 1.46 | 5.81 / 1.39 |

堆分配与行步长（`alloc_calls` / `alloc_bytes` / `ptr_array_bytes`；`step_median` 单位字节）：

| 形状 | static2d | flat_row / flat_col | ptr_pool | ptr_inorder / ptr_shuffled | 行宽 row_bytes | ptr_inorder 步长 | ptr_pool 步长 |
|---|---:|---|---|---|---:|---:|---:|
| 512x512 | 0 / 0 B | 1 / 2,097,152 B | 2 / 2,101,248 B | 513 / 2,101,248 B | 4096 | 4112 | 4096 |
| 2048x2048 | 0 / 0 B | 1 / 33,554,432 B | 2 / 33,570,816 B | 2049 / 33,570,816 B | 16384 | 16400 | 16384 |
| 4096x4096 | 0 / 0 B | 1 / 134,217,728 B | 2 / 134,250,496 B | 4097 / 134,250,496 B | 32768 | 32784 | 32768 |
| 512x8192 | 0 / 0 B | 1 / 33,554,432 B | 2 / 33,558,528 B | 513 / 33,558,528 B | 65536 | 65552 | 65536 |
| 8192x512 | 0 / 0 B | 1 / 33,554,432 B | 2 / 33,619,968 B | 8193 / 33,619,968 B | 4096 | 4112 | 4096 |
| 65536x64 | 0 / 0 B | 1 / 33,554,432 B | 2 / 34,078,720 B | 65537 / 34,078,720 B | 512 | 528 | 512 |

`ptr_inorder` 每行步长恒为 `row_bytes + 16`（glibc malloc 块头）；`ptr_pool` 所有步长恰好等于 `row_bytes`（`contiguous_steps = row_steps`）；`ptr_shuffled` 正向步数约一半、无一步恰好等于行宽。

`CODEGEN` 探针（同一块 `static2d_2048x2048`，7 轮）：编译期常量步长 22.92 ms（区间 21.79 至 24.82），运行期步长 26.04 ms（区间 20.04 至 27.92），差值在轮间波动范围内，不能解释静态数组列优先遍历相对堆上单块约 2 倍的差距。

## 正确性与消毒器

`results/run1.log` 中普通构建 5 组 122 条断言全过；ASan/UBSan 构建同样 5 组全过、无消毒器报告。`allocation_counts` 组在普通构建下核对 4 种堆布局的分配次数与字节数，在 ASan 构建下只核对静态数组体积与一次真实元素读写（ASan 会截获全局 `operator new`，计数钩子在消毒器构建中收不到调用，故用 `__SANITIZE_ADDRESS__` 分支区分）。基准 72 个组合与 9 个签名/类型探针 `verify=1`、`ok=1`。

## 重新生成对比图

```bash
python3 plot_ds_2d_array_memory_flatten.py \
  --log results/run1.log \
  --output ds-2d-array-memory-flatten.svg
```

脚本需要 matplotlib 与中文字体（PingFang SC / Hiragino Sans GB / Heiti SC / Arial Unicode MS 任一），图中所有数值（ns/元素、分配次数）均从日志的 `BENCH` / `ALLOC` 行解析。

## 边界

只测了单线程、`uint64_t` 一种平凡可复制元素、6 种形状、x86-64 虚拟机内的 G++ 13.3.0 `-O2`；没有采集 `perf`、硬件缓存计数器、TLB 缺失或 RSS，也没有测多线程、其他元素类型、编译器（Clang）与其他优化级别。耗时只对本次环境成立，不能把具体倍数外推到其他机器或形状。
