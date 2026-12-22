# std::vector 三指针、容量增长与搬迁语义实验

**对应教程**：https://geek-doc.cn/data-structures/intermediate/ds-vector-growth-internals.html（上线后生效）

观察 GCC 13 的 libstdc++ 中 `std::vector` 的三个内部指针、`size` 与 `capacity` 的关系，以及尾部追加、批量插入、`pop_back` 和 `clear` 对它们的影响。探针还统计分配次数、扩容时的旧元素数量，比较不抛移动、可能抛移动但可复制、仅能移动三种类型，并注入复制与移动构造异常。

## 适用范围

三指针名称和布局来自 GCC 13 使用的 libstdc++：`_M_start`、`_M_finish`、`_M_end_of_storage`。C++ 标准没有规定所有标准库都采用这三个成员，也不保证固定的扩容倍数。本程序通过派生探针类访问受保护的 `_M_impl`，没有把 vector 对象强制转换成指针数组；它只能用于 libstdc++，换到 libc++ 或 MSVC STL 时需要另写观察代码。

## 目录

```text
src/vector_probe.cpp       布局、容量、资源计数与异常注入探针
Makefile                   普通构建、功能检查和 sanitizer 目标
run.sh                     完整复现并保存原生与 sanitizer 日志
results/int-growth.csv     5 轮、每轮 40 次 push_back 的逐次记录
results/run.log            本次完整输出，含环境、头文件 SHA-256 和检查结果
```

CSV 每行包含轮次、push 序号、`size`、`capacity`、旧长度与旧容量、本次分配和释放次数、逻辑搬迁元素数、三个指针及布局检查结果。指针地址会随进程和分配器变化，容量与计数在相同实现和编译选项下可重复。

## 快速复现

需要支持 C++17 的 GCC 或 Clang、Bash 和 make。布局观察部分依赖 libstdc++，推荐使用 GCC 13。

```bash
bash run.sh
```

也可以分步执行：

```bash
make test       # 构建并依次运行 int、layout、values、exceptions
make sanitize   # 使用 ASan、UBSan 和 LeakSanitizer 重跑
make clean      # 删除 build/ 中的二进制和中间 CSV
```

在已有 `geek-eda:ccache` 镜像的机器上，可以在本目录执行：

```bash
docker run --rm --platform linux/amd64 \
  -v "$PWD:/work" -w /work geek-eda:ccache \
  bash run.sh
```

普通构建选项为 `-std=c++17 -O2 -Wall -Wextra -Werror -Wpedantic`；sanitizer 构建另加 `-O1 -g -fno-omit-frame-pointer -fsanitize=address,undefined`。脚本会先删除旧二进制，再编译到临时文件，只有编译成功才移动到正式路径；编译失败时不会运行旧程序。

## 本次结果

环境为 Ubuntu 24.04.5 LTS、x86_64、GCC/G++ 13.3.0，运行日期为 2026-12-22 UTC。五轮整数追加均得到相同的容量和计数：

| 第几次 push | 旧容量 → 新容量 | 本次逻辑搬迁旧元素 |
|---:|---:|---:|
| 1 | 0 → 1 | 0 |
| 2 | 1 → 2 | 1 |
| 3 | 2 → 4 | 2 |
| 5 | 4 → 8 | 4 |
| 9 | 8 → 16 | 8 |
| 17 | 16 → 32 | 16 |
| 33 | 32 → 64 | 32 |

每轮追加 40 次后，`size=40`、`capacity=64`；包括首次分配在内共 7 次分配，push 过程中释放 6 个旧缓冲区，累计搬迁 63 个旧元素。最后一个缓冲区在 vector 析构时释放。x86_64 上 `sizeof(std::vector<int>)` 与探针类型均为 24 字节。

另一个批量插入场景从 `size=2`、`capacity=4` 开始，一次插入 3 个元素。GCC 13 得到的新容量是 5，而不是 8。其 `_M_check_len(3)` 使用 `size + max(size, n)`，代入为 `2 + max(2, 3) = 5`；这不是所有插入或所有标准库都遵守的公式。

资源类型各追加 10 个元素，会在第 2、3、5、9 次 push 时搬迁 1、2、4、8 个旧元素，总计 15 个：

| 元素类型 | `noexcept` 移动 | 可复制 | 扩容时的实际选择 | 5 轮每轮计数 |
|---|---|---|---|---|
| 持有 `unique_ptr` 的资源类型 | 是 | 是 | 移动 | 15 次移动，0 次复制 |
| 移动构造可能抛异常的资源类型 | 否 | 是 | 复制 | 15 次复制，0 次移动 |
| 仅移动且移动可能抛异常 | 否 | 否 | 移动 | 用于异常场景 |

异常注入在 4 个元素、容量为 4 的容器即将扩到 8 个槽时触发，并让第二个旧元素的构造失败：

- 可复制类型在复制阶段抛异常后，`size=4`、`capacity=4`，三个内部指针不变，原有 4 个资源仍可读取；新缓冲区被释放，本次分配与释放计数各增加 1。关闭故障后重新追加成功，得到 `size=5`、`capacity=8`。
- 仅移动类型在第二个旧元素移动时抛异常后，容器的长度、容量和三个指针也没有改变，但第一个旧元素已经处于移动后状态，其资源指针为空。这个结果只代表本次 GCC 13 运行；对不可复制且移动构造抛异常的类型，标准不保证所有元素保持原状。

原生与 ASan/UBSan 构建均完成上述检查，日志中没有 sanitizer 报告。

## 边界

实验只覆盖单线程的 `int`、两种可复制资源类型和一种仅移动类型，没有测量墙钟延迟、RSS、缺页或分配器的实际复用行为，也没有注入内存分配失败。`relocated_elements` 是扩容时需要处理的旧元素数量；对 `int` 它不是复制构造函数调用次数，也不保证等于底层实际执行的机器搬移指令数。

GCC 13 对满足条件的平凡类型和标准分配器还有按位搬迁快路径。本实验的整数计数使用自定义分配器，走通用构造与销毁路径，因此不要把计数结果解释成源码中每条路径的指令级证据。
