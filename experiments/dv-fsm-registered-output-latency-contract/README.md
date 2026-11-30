# FSM寄存输出的延迟契约实验

**对应教程**：https://geek-doc.cn/chip-design/verification/dv-fsm-registered-output-latency-contract.html （上线后生效）

本实验让组合输出与寄存输出共用相同的状态转移和输入激励，仅从模块端口记录事件。寄存版把 `grant_comb` 打一拍，因此有效沿上的对应事件晚一个10 ns时钟周期；完全落在两个有效沿之间的 `inhibit` 脉冲会让组合输出变化，却不会成为寄存输出事件。

## 文件

- `fsm_output_contract.sv`：参数化RTL，两个实例仅输出级不同。
- `tb_output_contract.sv`：定向激励与黑盒事件CSV记录，不读取DUT内部状态。
- `check_events.py`：独立期望表，核对每个事件的时刻、值、拍间分类、事件数和六项10 ns延迟。
- `run.sh`：正常验收与故障反例的完整流程。
- `Makefile`：一键运行入口。

## 运行

需要 Icarus Verilog 与 Python 3：

```bash
make run
```

原始记录默认写入 `build/run1.log`，本文验收时的完整记录保存在 `logs/run1.log`。正常版应报告64项检查通过：组合输出10次事件，其中4次在拍间；寄存输出6次事件，全部在有效沿，六个对应边沿事件都比组合版晚10 ns。

定义 `BUG_BYPASS_REGISTER` 后，寄存输出被错误地直通为组合输出。独立检查器原始退出码必须为1，并报告76项检查中的28项错误；运行脚本还会精确匹配首错和汇总行，避免把任意失败当成预期负检。清理产物执行 `make clean`。

这里的时间与毛刺分类只适用于定向零延迟RTL仿真，不代表门级传播延迟、物理最小脉宽、功耗或时序签核结论。
