# 同步器级间组合逻辑变异实验

**对应教程**：https://geek-doc.cn/chip-design/verification/dv-synchronizer-comb-logic-mutation.html

用同一份异步输入激励比较正确两级同步器、级间缓冲、级间异或与双级多周期使能。实验分别保留 Verilator lint、本文结构规则与 Icarus Verilog 仿真的退出码；异或故障必须使原始仿真失败，正确源码随后以 `repaired` 名称复跑。

## 复现

需要 Docker（本地镜像 `geek-eda:0.2`）、Icarus Verilog 13.0 与 Python 3：

```bash
make run
```

若不用容器，可把 `run.sh` 中的 Verilator 调用换成本机命令。输出位于 `results/`：`summary.csv` 汇总退出码，每个变体保留 lint、结构检查、编译、仿真日志与 VCD。`structural_check.py` 只检查本文声明的小型结构契约，不是通用 CDC 或 RDC 签核工具；使能变体的 `REVIEW` 要求另外确认使能同步、脉冲保持与收敛时间预算。
