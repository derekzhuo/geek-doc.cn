# 移位寄存器边界自检实验

对应教程：https://geek-doc.cn/chip-design/verification/dv-shift-register-boundary-self-check.html（上线后生效）

本实验用 Icarus Verilog 验证参数化右向移位链：`q[0]` 接收 `din`，数据逐级移向 `q[N-1]`，`dout=q[N-1]`。Testbench 使用独立逐拍参考模型，对 N=1、2、4 分别运行单热点、双热点和全零序列，并记录输入、更新前状态、更新后状态和输出。

## 环境与复现

需要支持 SystemVerilog 2012 的 `iverilog`、`vvp`、GNU Make 和 Bash。本次结果由 Icarus Verilog 13.0 stable 产生。

```bash
make run
```

脚本每次重新编译正常版本并运行三个 N。正常 `vvp` 必须返回 0；汇总中的检查数为 37、73、181，错误数均为 0。完整组合日志为 `results/run1.log`，各场景单独日志也在 `results/`。

## 故障回归

`BUG_SWAP_FIRST_TWO` 将前两级的输入来源交换：第一级保持自身，第二级直接接收 `din`。这个变异至少需要两级，因此故障反例只运行 N=2 和 N=4，N=1 不参与该故障但仍参加全部正常回归。

`make run` 会分别执行故障版原始 `vvp`，要求它返回非零且日志含 `TEST_FAIL`；只有满足这两个条件，外层脚本才报告 `FAULT_EXPECTED_FAIL` 并最终返回 0。如果故障版意外通过，或者并非由自检判错而异常退出，外层脚本返回非零。

手动查看一个反例：

```bash
mkdir -p build
iverilog -g2012 -Wall -DBUG_SWAP_FIRST_TWO \
  -Ptb_shift_register.N=4 -s tb_shift_register \
  -o build/fault-N4.vvp shift_register.sv tb_shift_register.sv
vvp build/fault-N4.vvp
echo "$?"
```

最后一条命令应显示 1。单热点在输入采样当拍（`TRACE cycle=2`）进入错误的 `q[1]`，输入采样后的第 3 拍（`TRACE cycle=4`）提前到达输出；因此无需等待随机激励碰巧暴露问题。

`make clean` 只删除 `build/` 编译产物，不删除 `results/` 中的真实运行记录。
