# 双寄存器实验：分离固定时钟偏差与确定性周期抖动

**对应教程**：https://geek-doc.cn/chip-design/verification/dv-skew-jitter-testbench-separation.html （上线后生效）

本目录用同一个零延迟双寄存器 testbench 对比两类时钟激励：固定 skew 只平移捕获沿，确定性 jitter 序列逐周期改变捕获沿。所有场景共用数据历史、寄存器结构和采样检查，不调用随机数。

## 环境与运行

- Icarus Verilog 13.0，SystemVerilog 2012 模式。
- 时间单位为 ps；testbench 的 `timescale` 为 1 ns / 1 ps。
- 标称周期 10000 ps，发射时钟上升沿位于 5000、15000、25000 ps 等位置。
- 数据只在发射时钟下降沿改变，距最近捕获沿至少 3400 ps，避免用同刻竞争代替时钟变量实验。

```bash
make run    # 五个正常场景，日志写 results/run1.log
make fault  # 错误参考必须被捕获；vvp 非零，外层目标成功
make        # 依次执行以上两组
make clean  # 删除编译中间产物，保留结果
```

也可直接运行某个场景：

```bash
iverilog -g2012 -Wall -s tb -o build/dv_skew_jitter.vvp tb_skew_jitter.sv
vvp build/dv_skew_jitter.vvp +SCENARIO=3
```

## 场景与期望

| SCENARIO | 名称 | skew | 确定性 jitter 序列（ps） | 正常检查 |
|---|---|---:|---|---|
| 0 | zero | 0 ps | 全 0 | 功能基线通过 |
| 1 | skew800 | 800 ps | 全 0 | 捕获沿恒定晚 800 ps，周期仍为 10000 ps |
| 2 | skew1600 | 1600 ps | 全 0 | 捕获沿恒定晚 1600 ps，数据历史不变 |
| 3 | jitter_repeat | 0 ps | 0、700、-500、900，循环 | 逐沿差与重复序列一致 |
| 4 | jitter_nonrepeat | 0 ps | 0、700、-500、900、-1100、300、-800、1000、-200、400 | 十拍序列不循环，逐沿差一致 |

`fault` 场景在 `SCENARIO=1` 上启用错误参考：把固定的 800 ps 偏差再累加到下一拍，错误地预测第二拍捕获沿为 16600 ps，而实际为 15800 ps。该参考每拍多算 800 ps，仿真以 `$fatal` 非零退出；Makefile 确认非零状态后输出 `EXPECTED_FAULT_CAUGHT=1` 并成功返回。

## 日志读法

- `CONFIG` 给出场景、标称周期、偏差、拍数和单位。
- `DATA` 记录每次输入变化及数据历史索引。
- `EDGE` 记录发射/捕获沿时刻、实测周期和确定性偏移。
- `SAMPLE` 记录两级寄存器采样值、期望值及历史索引。
- `SELF_CHECK` 汇总检查数、错误数和边沿数；正常场景必须为 `TEST_PASS` 且退出码为 0。

零延迟模型中，捕获沿晚于同拍发射沿时会采到当拍刚更新的 q1；捕获沿同刻或更早时采用更新前的 q1。`SAMPLE` 的 `data_history_index` 因而由 S+J[n] 的正负决定。这只是非阻塞赋值与事件顺序的结果，不代表真实触发器的建立、保持或时钟到 Q 延迟。

模型只验证离散事件调度与数据历史，不含传播延迟、建立/保持时间、亚稳态或随机统计。通过结果不能外推为 STA、物理 jitter 分布或时序签核结论。
