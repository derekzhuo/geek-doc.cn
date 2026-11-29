# 时序违例下的三种解析模型与 X 乐观

**对应教程**：https://geek-doc.cn/chip-design/verification/dv-timing-violation-x-optimism.html

这个最小实验给三个捕获模型施加完全相同的正常向量和建立时间违例向量，再观察捕获值与消费端 `if (captured)` 的授权结果。三个模型分别是保持旧值、强制 X、以固定种子做一次二态随机解析。随机解析只是一次模型选择，不描述硬件分布，也不模拟亚稳态。

## 环境与运行

- Icarus Verilog 13.0，`iverilog` 与 `vvp` 均为该版本。
- 模型时间单位为 `1ns/1ps`，建立时间窗口设为 2 ns。
- 正常向量的数据在时钟沿前稳定 5 ns；违例向量的数据只提前 1 ns 变化。
- 建立时间窗口由行为代码显式检查，不依赖库单元或仿真器的 `specify` 时序检查能力。

```bash
./run.sh
```

也可以分别运行：

```bash
make run
make fault
```

`make run` 的正常仿真和自检退出码均为 0。`make fault` 中，故意认为“强制 X 模型在违例后必为 1”的错误参考会使原始 `vvp` 返回 1；Make 目标只在确认退出码恰好为 1 时返回 0。

## 实测结果

```text
NORMAL time=10000 hold=0/0 force_x=0/0 random=0/0
VIOLATION time=16000 hold=0/0 force_x=x/0 random=1/1
RANDOM_RESOLUTION value=1 note=model_choice_not_hardware_probability
X_OPTIMISM source_q=x consumer_grant=0
PASS normal_and_violation_vectors
vvp_run_exit=0
make_run_exit=0
```

每组的斜杠两侧依次是捕获值 `q` 和消费端授权 `grant`。强制 X 模型的源端为 X，但消费端 `if (x)` 走 `else`，因此授权为 0；固定种子随机模型本次解析为 1，所以授权为 1。保持旧值模型也得到授权 0，但它是沿用复位后的旧值，不是因为 X 被压成 0。

## 文件

- `timing_models.sv`：2 ns 建立窗口监视、三种捕获模型和乐观消费端。
- `tb_timing_models.sv`：定向向量与独立预期检查。
- `tb_wrong_reference.sv`：可检出的错误参考反例。
- `Makefile`、`run.sh`：编译、运行和退出码检查。
- `results/run1.log`、`results/fault.log`：原始运行记录。
- `results/timing_models.vcd`：正常与违例向量波形。

`make clean` 只删除编译中间目录，保留源码与运行记录。
