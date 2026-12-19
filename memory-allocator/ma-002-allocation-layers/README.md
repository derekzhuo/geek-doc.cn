# 内存分配器分层：malloc、new 与 PMR 上游关系

对应教程：https://geek-doc.cn/memory-allocator/fundamentals/ma-allocation-layers.html

这个包用三个小程序观察不同层次的职责：

1. `01_malloc_free.c`：`malloc` 提供原始存储，`free` 把使用权还给分配器；这里没有 C++ 对象构造或析构。
2. `02_new_delete.cpp`：`new` 表达式调用构造函数，`delete` 先调用析构函数；原始存储分配与对象初始化是两个不同阶段。
3. `03_pmr_upstream.cpp`：`unsynchronized_pool_resource` 以 `monotonic_buffer_resource` 为上游，后者再通过一个记录调用的 `memory_resource` 使用默认资源。程序打印实际到达上游的分配与释放次数。

这些输出用于说明调用关系，不是性能基准。标准只规定资源接口和生命周期，不规定池一次申请多少块、何时向上游取内存，也不保证不同标准库或版本的调用次数完全相同。请保留自己平台上的真实输出，不要把某次运行的次数当成固定常数。

## 复现

需要 C 编译器、支持 C++17 的 C++ 编译器和 make。

```bash
make
make run
```

记录环境与完整输出：

```bash
set -o pipefail
bash run.sh 2>&1 | tee results/run1.log
```

`make clean` 只删除本目录的 `build/`。程序不需要 root，不修改内核参数，也不进行性能计时。
