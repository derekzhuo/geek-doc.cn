# xv6 物理页分配器启动实验

对应教程：https://geek-doc.cn/xv6/intermediate/xv6-kalloc-physical-pages.html（教程上线后生效）

这个实验在 xv6-riscv 的 `kinit()` 之后运行一段只读为主的启动自测，记录物理页范围、空闲链长度、链头、连续分配与释放顺序，以及 `kalloc()`、`kfree()` 的填充字节。自测代码只进入临时实验内核；回归阶段会恢复 `kernel/kalloc.c`、`kernel/main.c` 和 `kernel/defs.h`，重新干净构建，再运行不带参数的完整 `usertests`。

## 固定环境

- xv6-riscv：`fa2ddcb7ca87a77af579380a6eafd5aff163b44f`
- Docker 镜像：`geek-eda:xv6`
- 镜像 ID：`sha256:2dd97e02e93d44e8f4e877671b38523c827bc2544dade2564ddb40561ece521c`
- QEMU 8.2.2，`riscv64-unknown-elf-gcc` 13.2.0
- QEMU `virt`、128 MiB RAM、1 个 CPU、`-nographic`
- 宿主机只需要 Bash、Docker 和 Python 3；校验脚本只使用 Python 标准库

`run.sh` 会核对镜像 ID 和源码提交，并把 `/opt/xv6` 复制到独立 Docker volume 中。它不会改写镜像内的参考源码，也不会改写宿主机上的 xv6 工作树。

## 运行

在本目录执行：

```bash
# 依次执行 trace 和 regression，结果写入 results/local-1
./run.sh

# 只运行启动分配器观察
PHASES=trace RESULTS_DIR=results/my-trace ./run.sh

# 只恢复基线并运行完整 usertests
PHASES=regression RESULTS_DIR=results/my-regression ./run.sh
```

`PHASES` 接受 `trace`、`regression` 或两者的空格组合，默认是 `trace regression`。`RESULTS_DIR` 默认是 `results/local-1`。如果目标结果文件已经存在，脚本会停止；确认要重跑同一目录时显式设置 `OVERWRITE=1`，旧的顶层结果文件会先复制到该目录的 `attempts/<时间戳>-<进程号>/` 下。

默认 Docker volume 和容器名带有本次进程号，结束后删除。需要保留工作卷以便检查时设置 `KEEP_VOLUME=1`，并记录脚本输出的 `VOLUME` 名称。也可以通过 `VOLUME=my-xo016-volume` 指定固定名称；复用旧卷时，脚本会先恢复三个原始文件，再核对完整源码哈希。

## 校验

```bash
# 与默认的两阶段运行对应
python3 verify_results.py --results results/local-1 --phases "trace regression"

# 分开保存结果时分别校验
python3 verify_results.py --results results/my-trace --phases trace
python3 verify_results.py --results results/my-regression --phases regression
```

校验不是搜索一行 PASS。它会根据 `BOOT` 中的 `end`、`pgend`、`phystop` 重新计算初始页数，逐次核对分配和释放后的链长、链头、`next`、页对齐与地址范围，检查四个页指针集合、第二次分配的 LIFO 顺序、最终链长和四个页各自只出现一次，另外核对填充字节与交错分配顺序。

回归部分读取 75 项测试清单，逐项匹配 `test <name>:` 与 `OK`，核对执行顺序、`ALL TESTS PASSED`、`usertests` 退出状态和 QEMU 返回码。xv6 的 shell 不展开 `$?`，因此没有数字回显时，校验依据最终结果标记与固定 `user/usertests.c` 中的 `exit(0)` / `exit(1)` 分支确定退出状态；若日志包含数字回显，则优先采用回显。结果写入：

- `verified-summary.json`：两阶段摘要与全部校验错误
- `parsed-trace.json`：逐事件字段
- `usertests-results.json` / `usertests-results.tsv`：75 项测试的分组与状态

## 结果文件

每次运行会按阶段保存：

- `environment.log`：UTC 时间、宿主机、Docker、镜像 ID、工具版本和固定配置
- `source-before.sha256`、`source-restored.sha256`：基线源码哈希与恢复后的核对记录
- `trace-build.log`、`trace-applied.diff`、`trace-build-hashes.txt`
- `trace.log`、`trace.raw.log`、`trace.json`：完整串口文本、原始字节流和会话计时
- `regression-build.log`、`regression-build-hashes.txt`
- `usertests-cpus1.log`、`usertests-cpus1.raw.log`、`usertests-cpus1.json`
- `test-inventory.txt`：quick / slow 共 75 项的执行清单

`trace` 和 `regression` 分别构建并保存自己的 `fs.img` 与 `fs.pristine`；每次启动 QEMU 前都从本阶段的干净文件系统副本恢复。

## 补丁与手动检查

`xv6-kalloc-selftest.patch` 只修改：

- `kernel/kalloc.c`：加入链长统计和启动自测，不改变正式 `kalloc()` / `kfree()` 的链表操作
- `kernel/main.c`：在 `kinit()` 之后调用一次自测
- `kernel/defs.h`：加入自测函数声明

想在自己的 xv6 工作树中查看改动，可在干净的固定提交上执行：

```bash
git apply --check /path/to/xv6-kalloc-selftest.patch
git apply /path/to/xv6-kalloc-selftest.patch
```

手工应用后，`make clean && make -j2 && make fs.img && make qemu CPUS=1` 即可观察串口输出。结束后用 `git restore kernel/kalloc.c kernel/main.c kernel/defs.h` 恢复；本目录的自动化脚本使用独立副本，不需要手工执行这一步。

## 实验边界

自测在单 CPU、启动早期、尚无其他内核分配活动时运行。它能确定这一构建下的初始页数、链顺序、LIFO 行为和填充字节，但不测量多 CPU 锁竞争、长期运行后的碎片分布、分配延迟或物理页耗尽路径。交错分配只展示空闲链顺序可以不同于物理地址顺序，不等于对外部碎片进行了量化。
