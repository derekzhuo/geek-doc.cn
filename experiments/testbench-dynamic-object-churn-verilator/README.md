# Verilator testbench 动态对象生命周期实验

**对应教程**：https://geek-doc.cn/concepts/cpp-perf/testbench-dynamic-object-churn-verilator.html（上线后生效）

## 实验问题

Verilator testbench 里，激励事务（transaction）用真实 SystemVerilog class 表达时，三种对象管理策略对长回归的分配压力与吞吐有什么不同：

1. NEW：每笔事务 `new` 一个 Transaction，用完丢弃句柄；
2. POOL：构造期预分配 K 个对象，free list 管理空槽，取用只做字段重写；
3. RING：预分配 K 个固定槽位，按轮转下标原地覆盖，无 free list。

三种策略处理同一条固定种子 xorshift32 事务流，事务级全字段校验和（含 8 字 payload）与 DUT 管脚级校验和必须逐位一致，性能对比才成立。

## 目录结构

```
rtl/sink.sv        一级流水 sink，下一拍原样吐出，刻意保持最小逻辑
tb/tb_pkg.sv       Transaction/Rng 与三种 driver 类，静态构造与复用计数器
tb/tb_top.sv       testbench 顶层，plusarg 切模式，双校验和对账与注错对照
cpp/tb_main.cpp    时钟翻转、CLOCK_MONOTONIC 计时、/proc VmHWM 峰值 RSS
Makefile           verilator --cc --exe --build --no-timing
functional.sh      三模式等价、尾包、异质槽位、注错阴性对照、构造计数断言
run.sh             容器内三模式 x 5 轮主测量，产出 summary.tsv
summarize.sh       按模式计算中位数、吞吐与区间，产出 medians.tsv
run-in-docker.sh   宿主机入口，复制进容器原生文件系统执行后回收 results/
results/           本次实测的原始日志、summary.tsv 与 medians.tsv
```

## 复现方式

推荐使用装有 Docker 与镜像 `geek-eda:ccache`（Verilator 5.020 / g++ 13.3 / Ubuntu 24.04）的环境复现本次记录；本机已安装 Verilator 5.x、g++ 与 GNU Make 时，也可以不依赖 Docker 直接运行。

```bash
# 宿主机：自动 docker cp 进容器原生文件系统，跑完回收 results/
CONTAINER=<运行中的容器名> bash run-in-docker.sh

# 或直接在容器内：
bash run.sh          # 构建 + 功能验证 + 三模式各 5 轮
bash functional.sh   # 只跑功能等价验证
bash summarize.sh    # 从已有 summary.tsv 重算中位数

# 本机 Verilator 入口（不依赖 Docker）
make
bash functional.sh
bash run.sh
```

可用环境变量调整主测量：`TXNS`（默认 2000000）、`ROUNDS`（默认 5）、`POOLK`（默认 16）。
仿真器 plusarg：`+MODE=NEW|POOL|RING`、`+TXNS=n`、`+POOL=k`、`+INJECT=<事务id>`。

## 测量方法与限制

- 每个模式的每一轮都是独立进程，墙钟时间取进程内 `clock_gettime(CLOCK_MONOTONIC)` 包住整个 eval 循环，峰值 RSS 读 `/proc/self/status` 的 VmHWM，按进程独立计费；镜像内没有 `/usr/bin/time`，不依赖外部计时工具。
- 五种轮次取中位数并保留 min/max；事务数刻意拉到 200 万，使单轮耗时在 1.7 秒以上，调度抖动不会淹没差异。
- 工程在容器原生文件系统编译运行，规避 bind mount 的 IO 噪声。
- 数据只能外推方向、不能照搬绝对值：Verilator 版本、优化档位、容器核数与负载、事务类大小（本实验为头部字段加 8 个 32 位 payload 字）都会改变具体数字。
- RSS 持平不代表分配免费：NEW 模式 200 万次构造的 CPU 成本真实反映在墙钟里，而仿真器内部对动态对象存储的回收复用使峰值驻留没有显著膨胀，两件事要分开读。

## 本次实测摘要（2026-12，Verilator 5.020，200 万笔，五轮中位）

| 模式 | 中位耗时 s | 吞吐 k 笔/秒 | 峰值 RSS KB | Transaction 构造次数 |
|---|---:|---:|---:|---:|
| NEW | 2.1633 | 924.5 | 3968 | 2000032 |
| POOL | 1.7119 | 1168.3 | 3968 | 32 |
| RING | 1.7203 | 1162.6 | 3968 | 32 |

三模式事务级与管脚级校验和完全一致（sb=0x67a85951ce150623，pin=0x795113a59599e7b8）。

## 兼容性备注（Verilator 5.020 实测）

- 跨类构造不能在别的类方法里写裸 `new(id, r)`，裸 `new` 只构造当前类；Transaction 提供静态工厂 `make/make_blank` 统一构造。
- 类方法的 `output` 参数放在输入参数之前会出现实参传递异常（Rng 句柄变成 null），把输入参数前置后消失，本工程统一按输入在前、output 在尾声明。
- 开放动态数组、queue、类静态成员、`$value$plusargs`、`$finish` 在 5.020 均正常工作；`--no-timing` 下时钟由 C++ 入口翻转，不能用 `#5` 延时，always 块里也不能用 `return`。
