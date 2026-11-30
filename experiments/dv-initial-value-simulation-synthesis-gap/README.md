# SystemVerilog initial 初值与同步复位对照实验

**对应教程**：https://geek-doc.cn/chip-design/verification/dv-initial-value-simulation-synthesis-gap.html

这个实验用两个一位寄存器对照 `initial` 初始化与同步复位，并把仿真观察、Yosys 通用网表属性和硬件上电结论严格分开。实验不包含任何 FPGA 厂商实现流程，也不据此推断具体 FPGA 的配置初值或 ASIC 的上电状态。

## 文件说明

| 文件 | 作用 |
|---|---|
| `initial_value.sv` | time 0 将 `q` 初始化为 1，随后在每个上升沿采样 `d` |
| `reset_value.sv` | 无初始化，在低有效同步复位后的上升沿将 `q` 写为 0 |
| `tb_initial_value.sv` | 共用时钟与输入序列，在 0、1、6、16、26 ns 输出观察记录 |
| `check_trace.py` | 核对运行标识、时间、记录数量和四态信号值，包含负向自检 |
| `check_netlist.py` | 读取 Yosys JSON，核对 `q` 的 `init` 属性是否存在及其值 |
| `make_mutants.py` | 分别把初值 1 改为 0、复位值 0 改为 1 |
| `run.sh` | 串联正常仿真、通用综合、故障变异和恢复运行 |

## 环境与复现

本次记录使用 Intel Core i7-9750H、macOS 26.5.2（x86_64）、Icarus Verilog 13.0 stable、Yosys 0.47 和 Python 3.15.2。需要 `bash`、`make`、`iverilog`、`vvp`、`yosys` 与 `python3` 可用。

```bash
make run
```

也可以直接执行 `./run.sh`。脚本会删除并重建本目录的 `build/` 和 `results/`，完整控制台记录写入 `results/run1.log`。需要单独复核已生成的网表时：

```bash
python3 check_netlist.py build/initial.json 1 initial
python3 check_netlist.py build/reset.json NONE reset
```

清理生成文件：

```bash
make clean
```

## 实测结果

正常仿真在 0、1 ns 得到 `(initial_q, reset_q)=(1,x)`；首个上升沿后的 6 ns 为 `(0,0)`；释放复位且 `d=1` 后，16 ns 为 `(1,1)`；最后 26 ns 为 `(0,0)`。这证明同步复位在首个有效时钟沿之前没有把 `reset_q` 立即变成 0，也说明 `initial_q` 的初值会被后续时钟赋值覆盖。

Yosys 通用网表中，`initial_value.q` 保留 `init='1'`，`reset_value.q` 没有 `init` 属性。该结果只描述本次 `proc; opt; write_json` 输出，不是具体器件的配置或上电证明。

初值变异在 0、1 ns 被检查器拒绝，复位变异只在 6 ns 被拒绝，两者的原始退出码均为 1。恢复原始 RTL 后，五个观察点重新全部通过，脚本最终输出：

```text
MUTATION_RESULTS initial_checker=1 reset_checker=1
RUN_PASS normal_vvp=0 normal_checker=0 recovery_vvp=0 recovery_checker=0 initial_checker=1 reset_checker=1
```

这里的非零变异退出码是预期结果；如果任一变异逃逸，`run.sh` 会以失败结束。
