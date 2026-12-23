# DS-017：手写 SmallVec 小缓冲优化（SBO）阈值与堆分配次数实测

**对应教程**：https://geek-doc.cn/data-structures/intermediate/ds-small-buffer-optimization.html（上线后生效）

一个 C++17 手写容器 `SmallVec<T, N>`：对象内嵌 `N` 个元素的内联槽位，长度不超过 `N` 时元素直接放在容器对象内部，不触碰堆；超过 `N` 才向堆申请缓冲区并按 2 倍扩容。`N = 0` 是同一份代码的纯堆分配基线。配套基准在 5 档内联阈值（0/2/4/8/16 个 `uint64_t`，即 0/16/32/64/128 字节）× 6 档负载大小（1/2/4/8/12/16 个元素，即 8/16/32/64/96/128 字节）上记录每次生命周期的耗时与堆分配次数，并对 `std::vector` 做同口径参照。

## 目录

```text
src/small_vec.hpp                SmallVec<T, N> 模板定义与计数声明
src/small_vec.cpp                计数变量与 uint64_t 五档阈值的显式实例化
src/test_small_vec.cpp           5 组 6,434 条断言（增长、布局、拷贝、移动、非平凡生命周期）
src/bench_small_vec.cpp          基准程序、全局 new/delete 计数与 std::string SSO 探针
Makefile                         手工构建入口
run.sh                           构建、测试、基准与 ASan/UBSan 检查
results/native.log               普通构建的测试输出
results/bench.log                普通构建的基准输出
results/sanitize.log             ASan/UBSan 构建的测试输出
results/run1.log                 本次完整控制台记录（361 行）
ds_small_buffer_optimization.py  读取 results/run1.log 生成对比图的脚本
```

## 快速复现

Linux 上准备 G++ 13 左右、Bash 与 make。直接跑完整流程：

```bash
bash run.sh
```

也可以分步执行：

```bash
make test       # 5 组断言测试（普通构建）
make bench      # 5 档阈值 × 6 档负载基准 + std::vector 参照
make sanitize   # 同一组测试在 ASan/UBSan 下运行
make clean      # 删除 build/
```

本次使用 `geek-eda:xv6` 容器中的 G++ 13.3.0（glibc 2.39）。若本机已有该镜像，可在本目录执行：

```bash
docker run --rm --platform linux/amd64 \
  -v "$PWD:/work" -w /work geek-eda:xv6 \
  bash run.sh
```

镜像不是复现前提。编译选项统一为 `-std=c++17 -O2 -Wall -Wextra -Werror -Wpedantic`；消毒器构建另加 `-g -fno-omit-frame-pointer -fsanitize=address,undefined`，运行时开启 LeakSanitizer 并在首个错误处停止。`uint64_t` 的五个阈值特化通过 `extern template` 放到 `small_vec.cpp` 独立编译单元，测试与基准调用的是外部符号（未启用 LTO）。

## 容器实现要点

- 字段为 `data_`、`size_`、`cap_` 三个机器字，外加 `alignas(T)` 的内联字节数组；`N = 0` 通过空基类优化不占内联字节，`sizeof(SmallVec<uint64_t, 0>) = 24` 字节。
- 构造时 `data_` 指向内联槽位、`cap_ = N`。`push_back` 发现 `size_ == cap_` 时调用 `grow()`：`cap_ == 0` 先取 1，之后每次翻倍；申请新缓冲区、逐个移动旧元素并析构旧元素，旧数据若在堆上则释放（内联时不释放）。新元素用 placement new 构造。
- 析构与 `clear()` 逐个析构元素；`release()` 只在 `data_` 不等于内联指针时释放堆缓冲区。是否处于内联态直接由指针与内联区地址比较得到，不额外存布尔标记。
- 拷贝构造/赋值逐个复制元素；移动构造/赋值遇到堆上的源时直接偷走指针并把源复位为空的内联状态（0 次分配），遇到内联的源时把内联元素搬到目标对象（0 次堆分配，但要逐元素复制）。测试用带存活计数的非平凡类型验证构造、析构、扩容搬迁和移动后没有对象泄漏或重复析构。

## 基准方法与结果

每次操作（一个生命周期）是：构造一个空容器 → 依次 `push_back` 负载 `k` 个 `uint64_t`（值为 seed+i）→ 读出 `k` 个元素求和 → 析构。计时区间内包含校验和累加与种子计算，所有阈值口径一致。每个组合跑 7 轮、每轮 200,000 次生命周期，计时前先热身 20,000 次；表中是 7 轮均值，单位 ns/次生命周期。

堆分配次数用两层独立计数交叉核对：容器内部的 `heap_alloc_calls`（每次 `grow` 申请与 `release` 释放）以及基准程序中替换的全局 `operator new` / `operator delete`。每轮核对三者关系：全局 new 增量 = 内部申请次数 = 按增长规则算出的理论次数，全局 delete 增量等于申请次数，结束时分配与释放平衡；任意一轮不符则该组合 `verify=0`。

本次 `results/run1.log` 的 7 轮均值（格式：ns/次 / 每生命周期堆分配次数）：

| 负载 k（字节） | N=0（纯堆） | N=2（16 B） | N=4（32 B） | N=8（64 B） | N=16（128 B） | std::vector 参照 |
|---:|---:|---:|---:|---:|---:|---:|
| 1（8 B） | 45.95 / 1 | 6.15 / 0 | 5.88 / 0 | 5.78 / 0 | 6.51 / 0 | 52.31 / 1 |
| 2（16 B） | 89.99 / 2 | 7.83 / 0 | 8.43 / 0 | 7.50 / 0 | 9.29 / 0 | 107.58 / 2 |
| 4（32 B） | 134.32 / 3 | 51.83 / 1 | 11.58 / 0 | 12.25 / 0 | 14.61 / 0 | 165.82 / 3 |
| 8（64 B） | 180.73 / 4 | 104.03 / 2 | 57.84 / 1 | 18.77 / 0 | 22.71 / 0 | 229.08 / 4 |
| 12（96 B） | 233.55 / 5 | 159.57 / 3 | 113.53 / 2 | 68.12 / 1 | 33.66 / 0 | 301.44 / 5 |
| 16（128 B） | 242.76 / 5 | 158.79 / 3 | 117.95 / 2 | 77.07 / 1 | 42.47 / 0 | 309.92 / 5 |

对象体积与 `std::string` 探针：

| 阈值 N | 内联字节 | `sizeof(SmallVec<uint64_t,N>)` | 100 万个对象的对象体占用 |
|---:|---:|---:|---:|
| 0 | 0 | 24 B | 22.9 MiB |
| 2 | 16 | 40 B | 38.1 MiB |
| 4 | 32 | 56 B | 53.4 MiB |
| 8 | 64 | 88 B | 83.9 MiB |
| 16 | 128 | 152 B | 145.0 MiB |

`PROBE` 行测到本机 libstdc++ 的 `std::string` 对象为 32 字节：长度 8 与 15 不分配（capacity 15），长度 16 与 32 各分配 1 次；这也是库实现给短字符串选的一个固定内联阈值。

## 实验边界

- 元素只有 `uint64_t`（平凡可复制、8 字节），阈值只取 0/2/4/8/16 五个点，没有扫描其他类型、其他增长因子或按字节对齐的内联容量。
- 基准把完整生命周期计入一次操作，包含函数调用、校验和累加与种子计算，没有单独测纯 `push_back`、纯析构或纯分配器耗时；容器方法走独立编译单元（未启用 LTO），没有测强制内联后的形态。
- 没有替换成其他堆分配器，没有采集 `perf` 事件、缓存命中率、RSS 或页错误，也没有测多线程、异常注入或分配失败路径；耗时差异不归因到具体微架构因素。
- 绝对耗时只对 `results/run1.log` 记录的机器、编译器与操作序列成立；`std::vector` 是参照对象，不是手写版必须追平的目标。

## 出图脚本

`ds_small_buffer_optimization.py` 只读取 `results/run1.log` 中的 `MATRIX` 与 `STDVEC` 行，不写死任何数字。需要 Python 3 与 matplotlib，并安装或系统自带中文字体（脚本优先 PingFang SC）：

```bash
python3 ds_small_buffer_optimization.py \
  --log results/run1.log \
  --output ds-small-buffer-optimization.svg
```
