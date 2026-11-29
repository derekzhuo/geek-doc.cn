# 锁存器使能毛刺与窄脉冲过滤实验

**对应教程**：https://geek-doc.cn/chip-design/verification/dv-latch-enable-glitch-audit.html（教程上线后生效）

比较零延迟组合使能与 4 ns 惯性延迟过滤模型。相同数据和复位条件下，向两条路径注入 0、1、2、3、4、5、7、10 ns 使能脉冲，并记录锁存输出的采样值。另一个用例旁路过滤路径，证明 2 ns 脉冲会被自检器捕获。

## 依赖与复现

需要支持 SystemVerilog 的 Icarus Verilog。本文记录使用 Icarus Verilog 13.0 (stable) (v13_0)。

```bash
make run    # 正常脉宽矩阵，生成 results/latch_enable_glitch.vcd
make fault  # 过滤旁路反例；原始 vvp 退出码应为 1，包装目标据此返回 0
make clean  # 只删除编译产物，不删除记录
```

`results/run1.log` 保存正常矩阵，`results/fault.log` 保存反例及原始退出码，`results/latch_enable_glitch.vcd` 保存完整波形。

## 本次记录

| 使能脉宽 | 零延迟直连 Q | 4 ns 过滤 Q |
|---:|---:|---:|
| 0 ns | 0 | 0 |
| 1 ns | 1 | 0 |
| 2 ns | 1 | 0 |
| 3 ns | 1 | 0 |
| 4 ns | 1 | 1 |
| 5 ns | 1 | 1 |
| 7 ns | 1 | 1 |
| 10 ns | 1 | 1 |

正常矩阵为 `RESULT PASS cases=8`，原始运行退出码为 0。过滤旁路反例中，2 ns 脉冲使 Q 变为 1，原始 `vvp` 退出码为 1；`make fault` 将这个预期失败核验为成功，外层退出码为 0。这里的“首个穿透点”仅指上述离散测试点。

## 模型边界

`latch_enable_models.sv` 中的连续赋值延迟用于演示惯性过滤，不是可综合的硬件滤波器。0 ns 与 4 ns 仅是本模型的参数；实测通过边界不能解释为任何工艺、单元或芯片的最小使能脉宽。实际设计应结合目标库、网表、时序约束与适当的动态仿真或硬件测量确定约束。
