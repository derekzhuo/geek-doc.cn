# 层次状态机进出动作的一次性检查

**对应教程**：https://geek-doc.cn/chip-design/verification/dv-hierarchical-fsm-enter-exit-actions.html（上线后生效）

这个实验用一个父状态机（`IDLE / ACTIVE / FAULT`）和 `ACTIVE` 内的子状态机（`PREPARE / RUN`）检查进入、退出动作是否恰好执行一次。`fault_inject` 会故意让父级退出脉冲在抢占后重复一次，用来证明检查器能够拒绝错误契约。

## 环境与运行

需要 Python 3.13、Icarus Verilog 和支持 Python 3.13 的 cocotb 2.1.0。不要把 cocotb 装进系统 Python，推荐独立虚拟环境：

```bash
python3.13 -m venv /tmp/dv-hierarchical-fsm-venv
/tmp/dv-hierarchical-fsm-venv/bin/pip install cocotb==2.1.0
make test PYTHON=/tmp/dv-hierarchical-fsm-venv/bin/python
```

正向回归包含三个独立测试：正常完成、RUN 中父级抢占、FAULT 后重新进入并正常完成。每个测试都检查六个端口脉冲的上升沿次数，并检查任何脉冲都不能连续保持两个周期。期望值来自各场景的动作契约，不读取 RTL 状态、父级或子级内部计数。

运行负向对照：

```bash
make negative PYTHON=/tmp/dv-hierarchical-fsm-venv/bin/python
```

这条命令预期以非零状态退出；精确诊断应包含 `CONTRACT FAIL duplicate_exit_rejected exit_active: observed=2 expected=1`。负向失败是故障注入生效的证据，不表示正向回归失败。本文验收时的完整正向与负向记录保存在 `logs/run1.log`。

清理本地编译产物：

```bash
make clean
```

## 文件

- `hierarchical_fsm.sv`：可综合的主从状态机、六个单周期动作脉冲，以及仅供负向测试的故障注入逻辑。
- `test_hierarchical_fsm.py`：cocotb 驱动、端口监视器、独立动作计数和契约检查。
- `run.py`：cocotb 2.1 的 Icarus 构建与回归入口。
- `Makefile`：正向回归、负向对照和清理入口。
