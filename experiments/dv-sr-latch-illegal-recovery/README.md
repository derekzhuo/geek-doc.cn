# SR 锁存器非法输入恢复实验

**对应教程**：https://geek-doc.cn/chip-design/verification/dv-sr-latch-illegal-recovery.html

这个最小实验比较 SR 锁存器在高电平有效非法输入 `S=R=1` 后的三种恢复方式：同时撤销、先撤销 R、先撤销 S。行为模型对 `11 -> 00` 使用保守 X 标记；两个门级实例只交换交叉耦合 NOR 的传播延迟，用来观察同一激励如何因事件次序不同而得到不同末态。

## 文件

- `sr_latch_behavioral.v`：保留非法输入历史的行为模型；同时撤销时把 `Q/QN` 标为 `XX`。
- `sr_latch_gate.v`：参数化 NOR 延迟的交叉耦合门级模型。
- `tb_sr_latch_recovery.sv`：三种恢复序列的自检 testbench，并生成 VCD。
- `tb_wrong_simultaneous_assumption.sv`：错误假设“同时撤销一定置位”的反例。
- `results/run1.log`：正常矩阵与错误假设的完整运行记录。
- `results/fault.log`：错误假设的原始仿真输出。
- `results/sr_latch_recovery.vcd`：正常矩阵的波形。
- `results/initial-history-model-failure.log`：开发过程中未区分非法态历史时的失败记录，保留用于说明行为模型不能只看当前输入。

## 运行

需要 Icarus Verilog。本文记录在 macOS 26.5.2、Icarus Verilog 13.0 (stable) (v13_0) 下运行，日期为 2026-11-30。

```bash
make run
make fault
```

`make run` 正常退出。`make fault` 内部运行一个应当失败的仿真：原始 `vvp` 退出码必须为 1；Makefile 检查到这一预期失败后，目标本身退出 0。

也可一次执行两组：

```bash
make all
```

## 实测结果

```bash
ILLEGAL t=5000 sr=11 behavior=00 gate=00 gate_rev=00
ACTION simultaneous_release
CASE simultaneous t=11000 sr=00 behavior=xx gate=01 gate_rev=10 accept=x
ILLEGAL t=16000 sr=11 behavior=00 gate=00 gate_rev=00
ACTION release_r_first
CASE r_first t=25000 sr=00 behavior=01 gate=01 gate_rev=01 accept=0
ILLEGAL t=30000 sr=11 behavior=00 gate=00 gate_rev=00
ACTION release_s_first
CASE s_first t=39000 sr=00 behavior=10 gate=10 gate_rev=10 accept=1
RESULT PASS cases=3 behavior_sim=xx gate_sim=01 gate_rev_sim=10
make_run_exit=0
```

这里 `gate` 的 Q/QN 延迟分别为 2 ns/1 ns，`gate_rev` 为 1 ns/2 ns。同时撤销时二者分别得到 `01` 和 `10`；先后撤销时，R 先撤销得到 `01`，S 先撤销得到 `10`。行为模型的 `accept = enable & q` 在同时撤销后为 X，展示未知值如何进入下游。

错误假设的原始结果：

```bash
ASSUME simultaneous release always produces q=1 qn=0
OBSERVED gate=01 at t=11000
FATAL: tb_wrong_simultaneous_assumption.sv:21: wrong deterministic assumption rejected
       Time: 11000  Scope: tb_wrong_simultaneous_assumption
wrong_assumption_exit=1
```

## 结论边界

这些延迟是教学用确定性参数，不是某个工艺库或器件的时序数据。仿真展示的是事件排序和四态逻辑传播，不能测量真实电路的亚稳态持续时间、振荡、失效率或最终取值概率。实际设计仍应避免非法输入，并以器件数据手册、静态时序分析和必要的板级测试完成签核。
