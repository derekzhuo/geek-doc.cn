# Verilator --x-initial 三档与唯一初值实验

**对应教程**：https://geek-doc.cn/eda/flow-verilator-x-initial-unique-compare.html （上线后生效）

未复位寄存器在上电时取什么值，取决于 Verilator 的 `--x-initial` 构建选项与运行时
`+verilator+rand+reset+` 模式。本实验用同一无复位计数器把三档行为和复位收敛性跑实。

## 目录

- `rtl/unreset_counter.sv`：USE_RESET 切换无复位/显式复位两种实现
- `tb/tb_xinit.sv`：采上电值与前 6 拍计数
- `cpp/tb_main.cpp`：C++ 时钟驱动（--no-timing 流程）
- `run1.log`：完整构建与运行实录

## 复现

```bash
make run     # 0 / fast / unique 三档 + unique 的运行时 rand/seed 矩阵
make reset   # 显式复位对照，三档必须收敛到同一初值
make all     # 一次跑完
make clean
```

环境：Verilator 5.054。注意 5.054 的 `--x-initial` 只接受 `0 / fast / unique`，
旧资料里的 `1` 已被移除，传入即报 `Unknown setting for --x-initial: '1'`
（探针输出与生成代码钩子计数见 `xinitial-1-rejected.log`）。

## 关键结论（以本机 run1.log 为准）

1. 默认运行时三档构建的上电值都是 `00`：unique 只在生成代码里挂上
   `VL_SCOPED_RAND_RESET_I`，真正取值由运行时 `+verilator+rand+reset+` 决定。
2. `rand+reset+0/1/2` 分别给出全 0、全 1、按变量唯一随机值；随机模式下
   `+verilator+seed+` 相同则结果逐位复现（本实验 seed=1 两次都是 `6e`，seed=2 为 `82`）。
3. 加显式复位后，三档构建的上电值全部收敛到 `00`——二态仿真的初值随机性不能替代
   真实的四态复位验证。
