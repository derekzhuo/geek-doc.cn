# 组合环路零延时仿真检测实验

**对应教程**：https://geek-doc.cn/chip-design/verification/dv-comb-loop-zero-delay-detection.html

这个实验比较三种容易混淆的现象：零延时奇反相环使仿真无法推进，带传播延时的反馈可以按仿真时间运行，带使能的三级环只在使能期间振荡。另用切断反馈的电路做负对照，并把 Yosys 的 SCC 结果和 Verilator 的 `UNOPTFLAT` 诊断保留下来。

## 运行

需要 Icarus Verilog、Yosys、Verilator、Python 3 和 Bash。在本目录执行：

```bash
make run
```

脚本先用 1.0 秒墙钟上限运行故障电路，要求 `bounded_vvp.py` 返回 124；再分别运行延时环、门控环和切断反馈电路，要求 `vvp` 返回 0。最后重跑三组正常电路，由 `scripts/check_results.py` 独立核对时间、状态、检查数、静态诊断以及重跑日志逐字一致。任何阶段不符合精确预期都会让整次运行失败，故障仿真不会无限等待。

本次记录的版本为 Icarus Verilog 13.0、Yosys 0.47、Verilator 5.054、Python 3.15.2。Yosys 的 `scc` 在 `read_verilog` 和 `hierarchy` 之后直接执行；本版本若先执行 `proc`，表达式优化会改变这个例子的网表，不能沿用相同的 SCC 预期。

## 文件

- `rtl/loop_zero.sv`：三个零延时反相器构成的故意故障环。
- `rtl/loop_delayed.sv`：带 2ns 赋值延时与关闭条件的反馈环。
- `rtl/gated_ring.sv`：带 1ns 延时和使能的三级环。
- `rtl/loop_cut.sv`：用独立 `seed` 输入替代反馈的恢复电路。
- `tb/`：四个定向测试台，包含独立写出的状态和采样时刻预期。
- `scripts/bounded_vvp.py`：墙钟限时器，超时才返回 124。
- `scripts/check_results.py`：事件序列、退出码、静态诊断和恢复重跑检查。
- `results/`：一次完整运行保存的真实分项日志与退出码。

这些结果只描述上述工具版本和定向用例，不代表所有模拟器、综合器或任意组合环路都有相同诊断。
