# FSM 场景覆盖空洞：双失败后恢复

**对应教程**：https://geek-doc.cn/chip-design/verification/dv-fsm-coverage-scenario-hole.html （上线后生效）

这个实验用一个六状态 FSM 说明：全部状态和全部声明转移都已执行，仍可能没有执行“连续两次失败后进入恢复并成功完成”的完整场景。

## 环境与运行

需要 Python 3.13、Icarus Verilog 和 GNU Make。cocotb 固定为 2.1.0。

```bash
python3.13 -m venv .venv
.venv/bin/pip install cocotb==2.1.0
make run
```

`run.sh` 依次执行两轮 cocotb 仿真，并由 `check_coverage.py` 从 JSON 中逐向量分段的历史独立重算状态、转移和场景命中数：

- `baseline`：五组定向序列达到 6/6 状态和 11/11 转移，目标场景命中 0 次；检查器以状态 2 报告缺口。
- `baseline_tampered`：把采集器自报命中数从 0 篡改为 1，分段历史不变；检查器重算仍为 0，以状态 3 报告汇总与历史不一致。
- `test_checker.py`：验证目标模式篡改会被拒绝，并验证跨段扁平化会制造 1 次假命中、分段重算则为 0 次。
- `full`：只补入双失败、恢复、成功这一组序列，达到 6/6 状态、11/11 转移，目标场景命中 1 次；检查器以状态 0 通过。

脚本仅在两次 cocotb 仿真都为 0、基线检查为 2、篡改检查为 3、检查器自测为 0、补测检查为 0 时返回成功，避免把预期缺口或伪造汇总误写成测试通过。结果写入 `results/baseline.json` 与 `results/full.json`，包含逐向量分段历史、每条转移的次数以及采集器自报汇总；自报字段只用于交叉核对，不作为覆盖判定依据。完整原始输出见 `logs/run1.log`。

## 文件

- `scenario_fsm.v`：可综合六状态 RTL。
- `tb_fsm.py`：cocotb 定向序列及状态、转移、场景采集。
- `check_coverage.py`：独立固定清单检查器；从逐向量分段历史重算覆盖，目标场景必须匹配连续历史 `FAIL1/FAIL2/RECOVER/DONE`。
- `test_checker.py`：跨段假命中、命中数篡改与目标模式篡改反例。
- `run.py`：使用 `cocotb_tools.runner` 编译并运行 Icarus。
- `run.sh`：保留六个原始退出状态并核对预期组合。
