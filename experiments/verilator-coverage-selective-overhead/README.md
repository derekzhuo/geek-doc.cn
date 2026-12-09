# Verilator 覆盖率插桩开销与选择性开启对照实验

**对应教程**：https://geek-doc.cn/eda/flow-verilator-coverage-selective-overhead.html （上线后生效）

同一个 8 车道 32 位 ALU 数据通路（`rtl/dut.sv` + `rtl/alu_lane.sv`）、同一份
C++ harness（`sim/tb.cpp`）、同一组确定性 LFSR 激励，只改 Verilator 覆盖率编译
开关，对照三种形态的真实成本：

- `base`：不加任何 `--coverage-*`，无插桩基线；
- `line`：只加 `--coverage-line`，行/分支计数点；
- `full`：`--coverage-line --coverage-toggle`，再加逐信号位翻转计数点。

每种形态记录冷构建墙钟、9 轮 200 万周期仿真的墙钟/User CPU/峰值 RSS、
coverage 数据文件体积与三种子合并后的分类型覆盖率，并验证三形态功能签名
（64 位折叠 checksum）逐位一致、基线形态不产生任何覆盖率产物。

另含两个边界验证：

1. `rtl/cov_off_demo.v` 演示 `/* verilator coverage_off */` 元注释——这是
   Verilator 唯一的模块级裁剪手段，属于源码级、需要重新 verilate，不存在
   运行时按模块/按测试采样计数的开关；
2. `tools/regression_demo.sh` 演示回归阶段选择性开启：功能阶段全员跑基线
   快二进制且零 `.dat`，覆盖率阶段只让指定测试跑插桩二进制、落盘并合并。

## 目录

```
rtl/                    dut/alu_lane 多车道数据通路 + coverage_off 演示模块
sim/tb.cpp              三形态共用 harness，VM_COVERAGE 宏守卫写盘调用
sim/tb_demo.cpp         coverage_off 演示模块的最小 harness
tools/measure.py        单子进程墙钟/User/System/RSS 测量（getrusage）
tools/cov_parse.py      按 v_line/v_branch/v_toggle 分类统计 .dat
tools/summary.py        measurements.csv 中位数与相对基线开销
tools/regression_demo.sh 两阶段回归编排演示
Makefile               三个独立 obj 目录的构建目标 + cov-off-demo
run.sh                 完整实验矩阵
verify.sh              确定性断言（不硬断言墙钟）
run-in-docker.sh       宿主机入口，容器内原生文件系统执行避免 IO 噪声
results/               实测快照（计时 CSV、dat、报告、日志）
```

## 复现

环境要求 Docker（镜像 `geek-eda:ccache`：Ubuntu 24.04、Verilator 5.020、
g++ 13.3、12 核）；本机直接跑则需要同等 Verilator 与 GNU make。

```bash
# macOS 宿主机（推荐，计时在容器原生文件系统内完成）
bash run-in-docker.sh

# 原生 Linux
bash run.sh && bash verify.sh
```

结束时看到 `VERIFY ALL-OK` 即全部确定性断言通过；计时数字随机器负载波动，
跨机器只引用倍数与排序，不直接比对绝对值。`make clean` 清理全部构建与工作产物。
