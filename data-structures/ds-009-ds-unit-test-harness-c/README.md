# DS-009：C 结构单元测试框架

**对应教程**：https://geek-doc.cn/data-structures/beginner/ds-unit-test-harness-c.html（上线后生效）

一个不依赖第三方测试库的 C11 单元测试小脚手架，用固定容量的 `int` 栈演示如何组织用例、区分继续执行的 `CHECK` 与立即返回的 `REQUIRE`，以及怎样用已知缺陷检查测试本身是否有效。修复版共 10 个用例、117 条断言；三个缺陷变体都应编译成功、运行失败，并被指定用例捕获。

## 目录

```text
src/stack.h                 栈状态码、结构与接口
src/stack.c                 修复版实现
src/test_harness.h          断言宏与用例注册表接口
src/test_harness.c          计数、失败位置、期望值与实际值输出
src/test_stack.c            10 个栈测试用例和显式用例表
variants/                   三个独立的单行语义缺陷变体
run.sh                      编译、运行、消毒器检查和缺陷对照
results/                    分项目日志与本次完整控制台输出留存
```

## 快速复现

Linux 上需要 GCC 或 Clang、Bash，以及 `awk`、`grep` 等常见命令。直接执行：

```bash
bash run.sh
```

没有 Docker 或该镜像时，直接使用本机 GCC/Clang 即可。若本机已有 `geek-eda:ccache` 这个本地镜像，也可以直接在容器中运行；它不是复现实验的前提，无需为了本例专门获取：

```bash
docker run --rm --platform linux/amd64 \
  -v "$PWD:/work" -w /work geek-eda:ccache \
  bash run.sh
```

脚本固定使用 `-std=c11 -O2 -Wall -Wextra -Werror -Isrc`。消毒器构建另加 `-g -fno-omit-frame-pointer -fsanitize=address,undefined`，并开启泄漏检查和遇到首个错误即停止。

`run.sh` 的整体退出码为 0，需要同时满足：

1. 修复版普通构建退出码为 0，汇总精确为 `tests=10 passed=10 failed=0 assertions=117 failures=0`，并有 `RESULT=PASSED`；
2. 修复版 ASan+UBSan 构建退出码为 0，具有同一条成功汇总和 `RESULT=PASSED`，且没有 AddressSanitizer、LeakSanitizer、UndefinedBehaviorSanitizer 或 `runtime error:` 报告；
3. 三个缺陷变体各自退出非 0 并输出 `RESULT=FAILED`；脚本会截取目标用例从 `FAIL <用例名>` 到对应 `END <用例名>` 的连续输出块，要求精确源码行号、实际值和期望值都位于这一个失败块内。

缺陷版返回非 0 是预期结果，不会让 `run.sh` 提前失败。若某个缺陷变体意外通过，失败来自无关用例，或者行号与实际值无法在同一失败块中对应，脚本最后会输出 `RUN_RESULT=FAIL`。

脚本会分别写入 `results/fixed-native.log`、`results/fixed-asan-ubsan.log` 和三个 `results/variant-*.log`。`results/run-all.log` 是本次完整控制台输出的留存，不由脚本自动生成；重跑时可用下面的命令同时显示并保存整份记录：

```bash
bash run.sh 2>&1 | tee results/run-all.log
```

## 栈接口与状态约定

容量固定为 4，元素按值保存在结构内部，不调用堆分配函数。

| 操作 | 成功 | 失败行为 |
|---|---|---|
| `stack_init` | 将 `size` 清零 | 传入 `NULL` 时直接返回 |
| `stack_push` | 写入栈顶并将 `size` 加一 | `NULL` 参数返回 `STACK_ERR_NULL`；已满返回 `STACK_ERR_FULL`，不修改内容和 `size` |
| `stack_pop` | 读出栈顶并将 `size` 减一 | 空栈返回 `STACK_ERR_EMPTY`；栈或 `out` 为 `NULL` 返回 `STACK_ERR_NULL`，失败时不修改状态 |
| `stack_top` | 读出栈顶但不移动栈顶 | 错误码与 `pop` 相同，成功后 `size` 不变 |
| `stack_size` / `stack_is_empty` / `stack_is_full` | 返回当前状态 | 这三个查询函数要求 `s` 非 `NULL` |

状态码数值为：`STACK_OK=0`、`STACK_ERR_NULL=-1`、`STACK_ERR_FULL=-2`、`STACK_ERR_EMPTY=-3`。失败时不向 `out` 写入，因此调用者可以用预置哨兵值检查输出是否被意外修改。

## 用例覆盖

| 用例 | 主要检查点 |
|---|---|
| `test_init_and_empty` | 初始化、空栈、非满栈 |
| `test_empty_pop_and_top` | 空 `pop`/`top` 的错误码，输出值和大小不变 |
| `test_single_push_pop_top` | 单元素、重复 `top`、`pop` 后归空 |
| `test_push_to_capacity` | 连续压入 4 项、满状态和最新栈顶 |
| `test_full_push_is_atomic` | 第 5 项返回满错误，大小和原有 LIFO 内容不变 |
| `test_lifo_pop_until_empty` | 弹出顺序、逐步减小的 `size`、弹空后的错误码 |
| `test_duplicate_values` | 连续多个 7 不被去重，数量与弹出次数一致 |
| `test_pop_then_reuse` | 弹出后槽位可再次写入，旧位置不影响新栈顶 |
| `test_null_arguments` | `NULL` 栈、`NULL` 输出指针及失败操作的状态保持 |
| `test_top_reflects_latest` | 多次压入后 `top` 读最新元素且不删除元素 |

`CHECK_INT`/`CHECK_STATUS` 失败后继续执行当前用例，便于一次看到多个状态偏差；`REQUIRE_INT`/`REQUIRE_STATUS` 失败后立即从当前 `void` 测试函数返回，用于前置条件已经不成立、继续操作会干扰判断的位置。两者都会增加断言计数，并打印源文件、行号、实际表达式与值、期望表达式与值。

## 三个缺陷变体的预期证据

| 变体 | 唯一的语义改动 | 应捕获它的用例 | 本次实际失败证据 |
|---|---|---|---|
| `stack_premature_full.c` | 容量从 `STACK_CAPACITY` 改成 `STACK_CAPACITY - 1`，第 4 项就被拒绝 | `test_push_to_capacity` | `src/test_stack.c:61`，`stack_push(&s, 40)` 实际为 `-2`，期望 `STACK_OK = 0`；该 `REQUIRE` 中止当前用例 |
| `stack_pop_no_dec.c` | `pop` 成功后不执行 `s->size--` | `test_lifo_pop_until_empty` | `src/test_stack.c:112`，第一次弹出后 `stack_size(&s)` 实际为 `3`，期望 `2`；后续还出现重复弹出 33、空栈判断失败 |
| `stack_top_first.c` | `top` 读取 `values[0]`，而不是 `values[size - 1]` | `test_top_reflects_latest` | `src/test_stack.c:208`，两次压入 5、6 后 `value` 实际为 `5`，期望 `6`；不会越界访问 |

行号对应当前版本的 `src/test_stack.c`，修改测试源码后可能移动；以输出中的文件、行号和表达式为准。三个变体都只改变一个语义点，没有制造越界、释放后使用或未定义行为，因此失败来自可观察的栈契约偏差，而不是崩溃或消毒器报警。

## 环境与边界

- 运行日期：2026-12-23；容器内 UTC 时间由 `run.sh` 记录。
- 环境：Ubuntu 24.04，x86_64，Linux 6.5.11-linuxkit；GCC 13.3.0。
- 编译选项：C11、`-O2 -Wall -Wextra -Werror`；消毒器为 ASan+UBSan，开启 LeakSanitizer。
- 本次普通构建与消毒器构建均为 10/10 用例通过、117/117 断言通过，消毒器没有报告。
- 栈只支持单线程下的固定容量 `int` 元素，没有动态分配、扩容、阻塞或并发同步。测试不证明不存在数据竞争、死锁、分配失败处理问题，也不构成数学上的完全正确性证明；ASan/UBSan 只覆盖相应的运行时内存与未定义行为检查，和断言测试互补。
