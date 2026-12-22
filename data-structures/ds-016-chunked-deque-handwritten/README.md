# DS-016：手写分块 deque（map-of-chunks）与三结构两端操作实测

**对应教程**：https://geek-doc.cn/data-structures/intermediate/ds-chunked-deque-handwritten.html（上线后生效）

一个只保存 `uint64_t` 的 C11 分块双端队列：用中控数组（map-of-chunks）保存固定 256 槽的块指针，两端 `push_front` / `push_back` / `pop_front` / `pop_back` 只改游标与块指针，不搬移已有元素。配套 C++17 基准在同一台机器上对照手写分块 deque、`std::deque`、`std::list` 与 `std::vector` 头插（`insert(begin)` / `erase(begin)`），并统计元素搬移次数。

## 目录

```text
src/chunked_deque.h             结构定义、中控数组与接口声明
src/chunked_deque.c             块分配/归还、中控数组扩容、两端读写实现
src/test_chunked_deque.cpp      6 组断言测试与 20 万次随机差分测试（对照 std::deque）
src/bench_chunked_deque.cpp     两端操作计时、std::vector 头插、元素搬移计数
Makefile                        手工构建入口
run.sh                          构建、测试、基准与 ASan/UBSan 检查
results/native.log              普通构建的测试输出
results/bench.log               普通构建的基准输出
results/sanitize.log            ASan/UBSan 构建的测试输出
results/run1.log                本次完整控制台记录
ds_chunked_deque_handwritten.py 读取 results/run1.log 生成对比图的脚本
```

## 快速复现

Linux 上准备 GCC/G++ 13 左右、Bash 与 make。直接跑完整流程：

```bash
bash run.sh
```

也可以分步执行：

```bash
make test       # 6 组断言测试（普通构建）
make bench      # 两端操作基准与搬移计数
make sanitize   # 同一组测试在 ASan/UBSan 下运行
make clean      # 删除 build/
```

本次使用 `geek-eda:xv6` 容器中的 GCC/G++ 13.3.0。若本机已有该镜像，可在本目录执行：

```bash
docker run --rm --platform linux/amd64 \
  -v "$PWD:/work" -w /work geek-eda:xv6 \
  bash run.sh
```

镜像不是复现前提。普通构建使用 `-std=c11` / `-std=c++17` 加 `-O2 -Wall -Wextra -Werror -Wpedantic`；消毒器构建另加 `-g -fno-omit-frame-pointer -fsanitize=address,undefined`，运行时开启 LeakSanitizer 并在首个错误处停止。

## 布局与块边界

- 块（chunk）固定容纳 256 个 `uint64_t`，即 2048 字节；中控数组 `map` 保存块指针，`map_base` 指向第一个已分配块，`map_used` 记录已分配块数。
- 一个元素的位置由三段坐标算出：`pos = map_base * 256 + front_off + i`，块号为 `pos / 256`，块内偏移为 `pos % 256`。队头是 `map[map_base][front_off]`，队尾由 `size` 推算。
- 第一个元素放在首块的偏移 128，前后各有 128 个槽位缓冲；`front_off` 走到 0 时向前申请新块，尾块写满时向后申请新块；中控数组满时容量翻倍并把块指针搬到新数组中央，不搬元素。
- 首块或尾块被弹出至空时立即释放该块；队列清空时归还唯一块并把 `map_base` 复位到中控数组中央。所有操作结束后 `chunk_allocs - chunk_frees == map_used`。
- 断言测试共 6 组、585,264 条断言、0 失败：空队列操作、FIFO 队头队尾顺序、向后跨块、向前跨块、中控数组扩容与清空复用、20 万次随机操作与 `std::deque` 逐项差分。普通构建与 ASan/UBSan 构建均通过，消毒器无报告。

## 基准方法与结果

两端操作前先预填充 `n` 个元素再开始计时（预填充不计时），元素为 `uint64_t`，每个结构每轮使用新对象。三种负载：`front`（`K` 次 `push_front` + `K` 次 `pop_front`，共 `2K` 次操作）、`back`（`2K` 次）、`mixed`（`K` 次 `push_front` 与 `push_back` 交替，再 `K` 次 `pop_front` 与 `pop_back` 交替，共 `4K` 次操作）。`n = 100000` 跑 5 轮，`n = 1000000` 跑 3 轮。

`std::vector` 头插每次搬移约 `n` 个元素，若在 100 万元素上做满 100 万次头插，元素搬移量约 `10^12` 量级，单轮不可接受，因此 `vector` 的 `K` 固定为 100000 规模 5000、1000000 规模 500，其余结构 `K = n`。`vector` 预先 `reserve(n + 2K + 16)`，计时期间不触发重分配。每轮核对弹出值的校验和。

本次 `results/run1.log` 的 5/3 轮均值（ns/op，越小越快）：

| n | 负载 | 手写分块 deque | std::deque | std::list | std::vector 头插 |
|---:|---|---:|---:|---:|---:|
| 100000 | front | 5.15 | 2.88 | 28.56 | 22,013.77 |
| 100000 | back | 3.71 | 1.95 | 31.91 | 0.77 |
| 100000 | mixed | 2.48 | 2.22 | 35.63 | 11,224.38 |
| 1000000 | front | 6.52 | 3.00 | 34.11 | 886,058.59 |
| 1000000 | back | 5.31 | 3.21 | 40.56 | 1.21 |
| 1000000 | mixed | 4.42 | 2.94 | 42.51 | 361,929.36 |

同一个 `front` 负载下的搬移计数（用可计数的元素类型，`K=100`，先预填充 `n` 个元素再清零计数）：`std::vector` 在 100000 规模每操作 100,050.00 次搬移、1000000 规模每操作 1,000,050.00 次；`std::list`、`std::deque` 与手写分块 deque 均为 0（手写版只写槽位，不调用元素的复制/移动）。

## 实验边界

- 块大小固定 256 个元素，没有扫描不同块大小；也没有扫描 `std::vector` 头插的其他位置或扩容因子。
- 元素仅 `uint64_t`（平凡可复制），没有测非平凡类型、分配器替换、多线程或异常路径。
- 手写版没有实现迭代器、范围删除或按下标插入；没有使用 `perf`、RSS 或缓存计数器，因此耗时差异不归因到具体微架构因素。
- 绝对耗时只对应 `results/run1.log` 记录的机器、编译器与操作序列；`std::deque` 是参照对象，不是手写版必须追平的目标。
