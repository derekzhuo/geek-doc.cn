# DS-011：手写动态数组

**对应教程**：https://geek-doc.cn/data-structures/beginner/ds-dynamic-array-handwritten.html（上线后生效）

一个只保存 `int` 的 C11 动态数组。实现重点是容量不变量、按索引访问、尾部弹出后的槽位复用、溢出检查、`realloc` 临时指针和句柄释放，不依赖第三方库。

## 目录

```text
src/int_array.h             状态码、不透明句柄与公开接口
src/int_array.c             动态数组实现
src/test_int_array.c        12 组行为测试和轻量断言
Makefile                    普通测试与 sanitizer 测试入口
run.sh                      构建、运行并核对普通和消毒器结果
results/native.log          普通构建输出
results/sanitize.log        ASan/UBSan/LSan 构建输出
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

本次使用 `geek-eda:ccache` 容器中的 GCC 13.3.0。若本机已有该镜像，可在本目录执行：

```bash
docker run --rm --platform linux/amd64 \
  -v "$PWD:/work" -w /work geek-eda:ccache \
  bash run.sh
```

镜像不是复现前提，无需专门获取。普通构建使用 `-std=c11 -O2 -Wall -Wextra -Werror -Wpedantic`；消毒器构建另加 `-g -fno-omit-frame-pointer -fsanitize=address,undefined`，运行时开启 LeakSanitizer，并在首个错误处停止。

## API 与状态约定

```c
da_status da_create(size_t initial_capacity, int_array **out);
da_status da_push(int_array *a, int value);
da_status da_get(const int_array *a, size_t index, int *out);
da_status da_set(int_array *a, size_t index, int value);
da_status da_pop(int_array *a, int *out);
size_t da_size(const int_array *a);
size_t da_capacity(const int_array *a);
void da_free(int_array **a);
```

状态码为 `DA_OK=0`、`DA_ERR_NULL=-1`、`DA_ERR_INDEX=-2`、`DA_ERR_EMPTY=-3`、`DA_ERR_NOMEM=-4`、`DA_ERR_OVERFLOW=-5`。

- `da_create(0, &a)` 只分配句柄，数据指针为 `NULL`、容量为 0；指定正数容量时预先分配对应槽位。
- `push` 在 `size == capacity` 时扩容：0 到 4，之后依次翻倍。只有扩容成功才更新 `data` 和 `capacity`，随后写入新元素并增加 `size`。
- `get` 和 `set` 要求 `index < size`。容量以内、逻辑长度以外的空闲槽位不能通过索引访问。
- `pop` 仅在非空时写出值并减小 `size`，不缩小容量，也不清空旧槽位；空数组返回 `DA_ERR_EMPTY`，不修改输出参数。
- `size` 和 `capacity` 要求句柄非 `NULL`。其他接口对无效指针进行检查；`da_free(&a)` 释放数据缓冲区和句柄并把 `a` 置为 `NULL`，重复清理是空操作。

## 测试结果

本次普通构建与 ASan/UBSan/LSan 构建均通过：

```text
TEST_SUMMARY tests=12 passed=12 failed=0 assertions=5214 failures=0
RESULT=PASSED
```

12 组用例覆盖空数组、指定初始容量、首次分配、连续扩容、满容量时追加、合法与非法索引、`set`、LIFO 弹出、空弹出、`pop` 后复用、重复值、NULL 参数、创建容量溢出、1,000 项操作序列和重复释放句柄。大规模用例逐条核对 1,000 个值，并逆序弹出核对。

## 失败路径与实验边界

扩容前检查容量翻倍和元素字节数是否可能超出 `size_t`。`realloc` 的返回值先写入临时指针，失败时返回 `DA_ERR_NOMEM`，不覆盖原数据指针，也不修改原容量和长度。

本次没有注入 `malloc`/`realloc` 分配失败，因此没有实际触发或测量 OOM 分支；只能根据 C 标准的 `realloc` 失败语义和代码结构说明原数组保持有效。创建时的容量溢出通过 `da_create(SIZE_MAX, &a)` 等输入实际测试；正常测试无法把数组增长到接近容量上限，因此扩容中的溢出分支没有被实际触发。

实现只支持单线程、按值保存的 `int`，不提供中间插入、删除、缩容、深拷贝或并发同步。测试与 sanitizer 不能证明所有输入组合、分配失败、数据竞争或数学上的完全正确性。

运行日期为 2026-12-23（本地日期）；完整日志记录的容器 UTC 时间为 2026-12-22T18:17:35Z，环境为 Ubuntu 24.04、x86_64、Linux 6.5.11-linuxkit。
