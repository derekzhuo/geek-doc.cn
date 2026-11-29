# 主从触发器边沿隔离实验

**对应教程**：https://geek-doc.cn/chip-design/verification/dv-master-slave-edge-isolation.html（教程上线后生效）

这个实验用两个电平敏感锁存器构成上升沿主从触发器，同时暴露内部主节点 `M` 与输出 `Q`。自检比较二者的当前值、最近事件时间、最近事件值和累计事件数，用来区分“输入只进入主级”和“输入已经穿透到输出”。

## 运行

需要 Icarus Verilog 13.0 与支持 Bash 的类 Unix 环境。

```bash
make run
```

该目标先运行正常结构，再运行反相相位结构。正常仿真必须退出 0；反相结构的原始 `vvp` 必须退出非零，且日志中必须出现 `TEST_FAIL` 与至少一个 `verdict=FAIL`，外层目标才返回 0。因此，`make run` 成功表示“正常版通过，而且错误版确实被检查器抓住”。

也可以分别运行：

```bash
make normal
make fault
```

`make fault` 是预期失败反例的包装目标：内部仿真失败是必要证据，包装目标在确认失败后返回 0。每次运行会重写 `results/run1.log`，单独运行时只包含对应部分。

## 结构与检查点

正常结构的连接关系为：

- `clk=0`：主锁存器透明，`M` 跟随 `D`；从锁存器关闭，`Q` 保持。
- `clk=1`：主锁存器关闭，`M` 保持；从锁存器透明，`Q` 跟随 `M`。
- 上升沿：主级刚关闭、从级打开，此前存于 `M` 的值传到 `Q`。

定义 `BUG_REVERSED_PHASE` 后，两级使能同时反相，结构变为下降沿采样。它不是与正常规格等价的设计，也不等于两个锁存器同相位造成的全透明短路；测试的目的正是证明它不能满足既定上升沿契约。

`tb_master_slave.sv` 在 0～37 ns 执行 14 个检查点。期望时间和事件数由激励计划独立给出，不从 DUT 当前状态反推。检查使用四态比较，因此未知值也会形成失败。

## 本次结果

- 工具：Icarus Verilog 13.0 stable，`vvp` 13.0。
- 正常版：14 个检查点全部通过，`errors=0`，`NORMAL_VVP_EXIT_CODE=0`。
- 反相版：14 个检查点全部失败，`errors=14`，`FAULT_VVP_EXIT_CODE=1`。
- 外层回归：`FAULT_MUTATION_CAUGHT=yes`，`MAKE_TARGET_EXIT_CODE=0`。
- 正常版共有 10 次 M 事件、3 次 Q 事件；最后一次有效 Q 值变化发生在 20 ns。28 ns 与 36 ns 的上升沿没有制造多余 Q 事件，因为 Q 已经是 1。

## 文件

- `master_slave_ff.sv`：正常与反相相位两级锁存模型。
- `tb_master_slave.sv`：定向激励、内部节点监视和自检。
- `run.sh`、`Makefile`：编译、运行、原始退出码保留和预期失败判定。
- `results/run1.log`：版本、完整命令、两组输出与退出码。
- `results/normal.log`、`results/fault.log`：两次原始仿真各自的完整输出。
- `results/normal.vcd`、`results/fault.vcd`：包含 `clk`、`D`、`M`、`Q` 与检查器状态的小体积波形。

所有结论仅适用于这份零延迟行为模型和已执行向量。1 ns 网格是仿真坐标，不是传播延迟、建立时间或保持时间；实验没有覆盖同刻竞争、非零单元延迟、亚稳态、全部主从实现或完整故障覆盖率。
