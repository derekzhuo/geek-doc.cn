# 部分寄存器复位审查实验

**对应教程**：https://geek-doc.cn/chip-design/verification/dv-reset-partial-register-state-audit.html （上线后生效）

这个实验用同一个寄存器事务接口比较四种实现：全复位、仅清有效位的部分复位、复位时保留有效位的故障版，以及复位后重新输出旧数据的故障版。cocotb 的事务期望只由输入激励产生，日志审计程序再从逐拍输入重新计算所有输出有效窗口，不信任 DUT 内部状态或结果计数。

## 环境

- Icarus Verilog 13.0
- Python 3.13
- cocotb 2.1.0

在仓库本目录准备隔离环境：

```bash
python3.13 -m venv .venv
.venv/bin/pip install cocotb==2.1.0
```

## 运行

```bash
./run.sh
```

脚本依次运行 `full`、`partial_good`、`keep_valid`、`stale_requeue`。前两个仿真应返回 0，后两个故障仿真在当前工具链下应返回 2；外层只有在故障被指定检查捕获时才成功。`results/` 保存四个仿真各自的原始记录，`audit_logs.py` 还会验证空日志、缺失日志、伪造计数、旧日志复用，以及移除两种核心故障后能否被拒绝。

时序采用同步低有效复位，时钟周期 10 ns。所有检查均在有效沿后的只读阶段执行，避免非阻塞赋值更新前的竞争。
