# 内存所有权与生命周期实验

**对应教程**：https://geek-doc.cn/memory-allocator/fundamentals/ma-allocation-ownership-lifetime.html （教程上线后生效）

这个实验用三个独立程序区分原始存储、对象生命期和释放责任：

1. `malloc_free`：`malloc` 取得原始存储，函数按约定接管并调用 `free`，释放后不再访问旧指针。
2. `unique_ptr_ownership`：`unique_ptr` 通过移动转移独占所有权，`get` 只创建非拥有观察者，`reset` 和 `release` 的责任不同。
3. `pmr_lifetime`：同一个 `pmr::vector<Artifact>` 分别使用 monotonic、unsynchronized pool 和 synchronized pool 资源，记录构造、析构、原始存储分配、上游释放和 `release()` 的先后顺序。

示例不包含释放后使用、重复释放或其他未定义行为。错误用法只在教程的注释代码中说明，不会编译或执行。

## 环境

本轮实际运行环境：

- Ubuntu 24.04.5 LTS，x86-64 容器；内核报告为 Linux 6.5.11-linuxkit。
- cc / g++ 13.3.0（Ubuntu 13.3.0-6ubuntu2~24.04.1）。
- C11 与 C++17。
- 普通构建参数：`-O2 -g -Wall -Wextra -Werror`。
- 实验日期：2026-12-22（本地日期；运行日志的 UTC 时间为 2026-12-21T17:36:42Z）。

PMR 向上游请求的块大小、对齐参数、构造资源时的预分配以及释放次数由标准库实现决定，不是跨平台常量。这个实验只核对所有权和调用顺序，不测量性能。

## 编译与运行

在本目录执行：

```bash
make
./build/malloc_free
./build/unique_ptr_ownership
./build/pmr_lifetime
```

或者一次完成清理、编译和运行，并保存完整日志：

```bash
set -o pipefail
bash scripts/run.sh 2>&1 | tee results/run1.log
```

使用已有容器镜像复现：

```bash
docker run --rm -v "$PWD:/work" -w /work geek-eda:ccache bash scripts/run.sh
```

`scripts/run.sh` 会先删除并重建 `build/`，随后依次运行三个程序。每个程序都有断言计数；任何断言失败都会输出行号并以非零状态退出。

本轮结果：

| 程序 | 断言数 | 失败数 | 结束时存活的 Artifact |
|---|---:|---:|---:|
| `malloc_free` | 4 | 0 | 不适用 |
| `unique_ptr_ownership` | 10 | 0 | 0 |
| `pmr_lifetime` | 33 | 0 | 0 |

PMR 程序还检查每种资源确实向上游取得过存储，并在调用 `release()` 后观察到上游释放。这里的计数只覆盖示例中的 tracing upstream，不包含标准库或进程其他部分的分配。

## 对象与资源的顺序

`pmr_lifetime` 的每个场景都按以下顺序执行：

1. 构造资源，再构造使用该资源的 vector；资源的声明周期覆盖整个 vector。
2. `reserve(3)` 分配容量，随后构造三个 `Artifact`。
3. `pop_back()` 析构末尾元素；`clear()` 析构剩余元素。此时 `size()==0`，但 `capacity()==3`，vector 仍保留容量。
4. vector 离开作用域，析构自身并通过 allocator 处理容量存储。
5. 在 vector 已销毁后调用 `resource.release()`，资源才把保留的块批量还给上游。

`release()` 只处理资源管理的存储，不会替调用方析构元素。若省略显式 `release()`，资源自身析构时仍可释放其存储，但必须保证它的析构晚于所有使用它的容器和对象。

`unsynchronized_pool_resource` 与 `synchronized_pool_resource` 的差别在并发同步，不在对象析构规则。示例保持单线程，不据此比较两者性能。

## 附加检查

三个程序另用 AddressSanitizer 和 UndefinedBehaviorSanitizer 运行过，启用 `detect_leaks=1`，未报告内存错误、未定义行为或泄漏；完整输出保存在 `results/sanitizer-run.log`。

复现命令：

```bash
make clean
make -j2 \
  CFLAGS="-O1 -g -Wall -Wextra -Werror -std=c11 -fsanitize=address,undefined -fno-omit-frame-pointer" \
  CXXFLAGS="-O1 -g -Wall -Wextra -Werror -std=c++17 -fsanitize=address,undefined -fno-omit-frame-pointer"
ASAN_OPTIONS=detect_leaks=1:halt_on_error=1 ./build/malloc_free
ASAN_OPTIONS=detect_leaks=1:halt_on_error=1 ./build/unique_ptr_ownership
ASAN_OPTIONS=detect_leaks=1:halt_on_error=1 ./build/pmr_lifetime
```

其他标准库版本可能产生不同的 PMR 日志细节；断言关注的是本示例可验证的正确顺序，不应把某次运行的上游字节数写成标准保证。
