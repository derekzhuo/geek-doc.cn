# 周期仿真与事件仿真冒烟选择实验

**对应教程**：https://geek-doc.cn/eda/flow-cycle-vs-event-smoke-selection.html（上线后生效）

这个实验用同一个三级流水 ALU、同一份 SystemVerilog testbench 和同一组确定性向量，比较 Icarus Verilog 与 Verilator 在三类冒烟任务中的边界：

- **周期功能核对**：两边读取相同 4,096 拍向量，比较错误数、checksum 和 valid 计数；
- **长激励墙钟时间**：同一 testbench 生成 500,000 拍 LCG 激励，各跑 7 个独立进程；
- **语义探针**：分别观察惯性延迟、窄脉冲、高阻和未知态在两个仿真器中的差异。

实验目的不是给出通用仿真器速度排名，而是帮助在项目早期判断：哪类冒烟应优先选周期模型，哪类问题必须保留事件驱动或四态仿真。

## 环境

- Ubuntu 24.04；
- Icarus Verilog 12.0；
- Verilator 5.020；
- g++ 13.3、GNU Make 4.3、Python 3.12。

Debian/Ubuntu 可先安装：

```bash
sudo apt-get install -y iverilog verilator make python3
```

## 一键复现

```bash
make clean all
```

该目标依次执行：生成向量、编译 Icarus/Verilator 测试台、功能核对、延迟与四态探针、7 轮基准和结果校验。最后看到以下输出表示归档结果与当前源码一致：

```text
validate ok: functional, benchmark, delay and four-state probes passed
```

也可以分步运行：

```bash
make vectors     # 生成 vectors/pipe_alu_basic.vec
make build       # 编译两套测试台
make functional  # 共同向量功能核对
make probes      # 延迟和 X/Z 语义探针
make bench       # 500,000 拍、每器 7 轮基准
make validate    # 校验结果指纹和关键探针输出
```

可调参数：

```bash
make bench CYCLES=100000 ROUNDS=3
```

默认档案严格校验 4,096 拍功能向量、500,000 拍基准和每器 7 轮结果；自定义基准仍要求两个仿真器的周期数、checksum 和 valid 计数一致，但不会把默认档案的固定指纹套用到自定义周期数上。

## 目录结构

```text
rtl/pipe_alu.sv              三级流水 ALU
tb/pipe_alu_tb.sv            双仿真器共用 testbench
tools/gen_vectors.py         Python 参考模型和确定性向量生成器
tools/run_common.sh          共同向量功能运行
tools/run_bench.py           多进程墙钟基准
tools/run_probes.sh          延迟与四态探针
tools/validate.py            结果校验
probes/delay_probe.sv        assign 延迟和窄脉冲探针
probes/four_state_probe.sv   高阻与未知态探针
vectors/pipe_alu_basic.vec   4,096 拍确定性向量
results/                     小体积文本日志和 TSV 证据
```

`build/` 只保存编译产物，已由 `.gitignore` 忽略；仓库保留源码、输入向量、脚本、README 和必要文本结果。

## 默认档案的实测结果

共同功能向量：

```text
RESULT engine=icarus cycles=4096 errors=0 checksum=732c valid_count=2071
RESULT engine=verilator cycles=4096 errors=0 checksum=732c valid_count=2071
```

500,000 拍 LCG 长激励、每器 7 个独立进程的中位数如下。该数字只代表当前 testbench、编译选项和机器负载，不能外推成所有设计的通用加速比。

| 仿真器 | 轮数 | 周期数 | 中位墙钟 | 最小–最大 | checksum | valid 计数 |
|---|---:|---:|---:|---|---|---:|
| Icarus Verilog | 7 | 500,000 | 2731.449 ms | 2695.521–2780.886 ms | `a0f2` | 249,877 |
| Verilator (`--timing`) | 7 | 500,000 | 345.973 ms | 343.435–358.714 ms | `a0f2` | 249,877 |

## 探针怎么读

`probes/delay_probe.sv` 的时间戳按 1ps 精度输出，`8000` 即 8ns。Icarus 在这组参数下过滤了持续 2ns 的窄脉冲，只保留长脉冲；Verilator 5.020 启用 timing 时，该探针观察到窄脉冲传到了输出。切到 `--no-timing` 后，编译日志给出 `STMTDLY` 警告，运行时不再按延迟时刻调度。

`probes/four_state_probe.sv` 先驱动已知值，再关闭三态输出，最后写入 `x`。Icarus 保留 `zzzz` 和 `01x0`，`$isunknown` 为 1；Verilator 的二态建模把对应值收敛为 `0000` 或 `0100`，`$isunknown` 为 0。因此，未初始化、高阻和 X 传播问题不能只靠二态周期仿真关闭。

## 使用边界

- Verilator 的基准使用同一个 testbench 并显式启用 `--timing`，不是关闭 timing 后的极限吞吐数据；
- 事件仿真中的 `assign` 延迟探针不能替代静态时序分析，也不证明 setup/hold 或硅片延迟；
- SDF 反标、门级延迟、X 初始化策略和复位完备性需要单独的流程与证据；
- 不同 Verilator 版本、编译参数和设计写法可能改变延迟调度或警告行为，复现时先记录工具版本。
