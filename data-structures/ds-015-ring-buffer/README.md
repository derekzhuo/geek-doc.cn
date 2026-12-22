# DS-015：手写定长环形缓冲区

**对应教程**：https://geek-doc.cn/data-structures/intermediate/ds-ring-buffer.html（上线后生效）

一个只保存 `uint32_t` 的 C11 定长环形缓冲区，对照实现三种形态：计数法（`head`/`tail`/`count`）、留空法（始终空一格）、单生产者单消费者（SPSC，Single Producer Single Consumer）原子环。容量必须是 2 的幂，下标用掩码 `& (cap - 1)` 取模；支持满时拒绝（`RB_REJECT`）与覆盖最旧元素（`RB_OVERWRITE`）两种策略。

## 目录

```text
src/ring_buffer.h           状态码、策略枚举与三种环的结构及接口
src/ring_buffer.c           计数法、留空法与 SPSC 实现
src/test_ring_buffer.c      13 组测试、SPSC 双线程压力与定量计时
Makefile                    普通测试与 sanitizer 测试入口
run.sh                      构建、运行并核对普通和消毒器结果
results/native.log          普通构建输出
results/sanitize.log        ASan/UBSan 构建输出
results/run1.log            本次完整控制台记录
```

## 快速复现

Linux 上准备 GCC 或 Clang、Bash 和 make。直接运行完整检查：

```bash
bash run.sh
```

也可以使用 Makefile：

```bash
make test
make sanitize
```

本次使用 `geek-eda:xv6` 容器中的 GCC 13.3.0。若本机已有该镜像，可在本目录执行：

```bash
docker run --rm --platform linux/amd64 \
  -v "$PWD:/work" -w /work geek-eda:xv6 \
  bash run.sh
```

镜像不是复现前提，无需专门获取。普通构建使用 `-std=c11 -O2 -Wall -Wextra -Werror -Wpedantic`；消毒器构建另加 `-g -fno-omit-frame-pointer -fsanitize=address,undefined`，运行时开启 LeakSanitizer，并在首个错误处停止。

## 两种满空判定

- 计数法：`count` 记录当前元素数；`empty` 为 `count == 0`，`full` 为 `count == cap`。`push` 后 `tail = (tail + 1) & mask` 且 `count++`，`pop` 后 `head = (head + 1) & mask` 且 `count--`。容量 N 可放 N 个元素。
- 留空法：不使用 `count`；始终保留一个空槽，`head == tail` 判空，`(tail + 1) & mask == head` 判满，元素数由 `(tail - head) & mask` 算出。容量 N 实际只能放 N-1 个元素（代码里 `rbs_usable()` 返回 `cap - 1`）。
- 满时策略：`RB_REJECT` 返回 `RB_ERR_FULL` 且不改变状态；`RB_OVERWRITE` 先让 `head` 前移一格丢弃最旧元素，再写入 `tail` 槽，计数或满状态保持。
- SPSC 环：生产线程只写 `tail`、消费线程只写 `head`，均用 `memory_order_release` 发布、`memory_order_acquire` 读取对方指针，缓冲区由调用者提供，容量同样要求 2 的幂且至少为 2。

## 测试结果

本次普通构建与 ASan/UBSan 构建均通过：

```text
TEST_SUMMARY tests=13 passed=13 failed=0 assertions=121286 failures=0
RESULT=PASSED
```

13 组用例覆盖构造参数（含非 2 的幂、容量 1、字节数溢出）、计数法与留空法的空/满/FIFO 顺序、绕回边界（`head`/`tail` 越过数组末尾）、满拒绝与覆盖策略、NULL 参数、重复值、单线程 20,000 次交替读写校验和（两种约定各一组）、双线程 1,000,000 项 SPSC 顺序与校验和，以及 1,000,000 次 `pop+push` 配对的单线程耗时检查。普通构建与消毒器构建得到相同的断言总数与失败数；SPSC 用例输出 `produced=1000000 consumed=1000000 sum=500000500000 xor=0x000f4240 mismatches=0`。

## 实验边界

测试只覆盖 `uint32_t` 元素、单进程内的双线程 SPSC 和 2 的幂容量；没有做弱内存序 CPU 上的压力验证，也没有做多生产者/多消费者（MPMC）场景。`RB_OVERWRITE` 只覆盖最旧元素，不提供按内容丢弃或阻塞等待接口。真实耗时受机器、编译器和缓存状态影响，只对应 `results/run1.log` 记录的条件。
