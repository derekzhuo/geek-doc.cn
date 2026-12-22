# MA012：malloc chunk 头布局探针

这个实验包只保留源码、脚本、Makefile、说明和原始日志，不保留编译产物。

## 内容

- `ma_chunk_header_probe.c`：按 glibc 2.39 x86_64 的 `malloc_chunk` 前两个字段解析用户指针前的 16 字节，并对照 `malloc_usable_size()`。
- `Makefile`：固定 `gcc -O2 -g -Wall -Wextra -Werror -std=c11 -D_GNU_SOURCE` 编译。
- `run.sh`：记录环境、编译、运行并把完整输出写入 `results/run1.log`，退出时删除二进制。
- `results/run1.log`：本次固定环境下的原始输出。

## 观察点

1. 普通分配返回的用户指针 `p` 之前 16 字节分别落在 `p[-16]`（`prev_size`）和 `p[-8]`（`size`）。
2. `size` 低三位分别是 `P/PREV_INUSE`、`M/IS_MMAPPED`、`A/NON_MAIN_ARENA`；读取 chunk 总尺寸时需要清掉这三位。
3. 当前一块仍在用时，下一块的 `prev_size` 位置可以被上一块用户数据覆盖；当前一块释放到普通空闲区后，下一块的 `P` 变 0，`prev_size` 才承载上一块尺寸。

## 复现

在 Ubuntu 24.04 / glibc 2.39 / x86_64 容器中进入本目录：

```bash
bash run.sh
```

脚本最后打印 `DONE checks=... failed=...`；`failed` 为 0 表示本次断言全部通过。换到别的 glibc 版本、架构或分配器时，应把它当成新的实验重新跑，不要沿用本日志里的字段解释。
