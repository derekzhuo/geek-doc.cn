# 独热 FSM 综合不变量实验

**对应教程**：https://geek-doc.cn/chip-design/verification/dv-onehot-fsm-synthesis-invariants.html （上线后生效）

这个实验用同一份参数化三状态独热 FSM 检查三件事：正常轨迹中的 `$onehot0`、任意全零或多热编码后的下一拍默认恢复，以及 `STATE_W` 在展开和完整综合后的实际寄存器位数。实验不把独热编码本身当作安全证明。

## 文件

- `rtl/onehot_fsm.sv`：参数化 RTL；`FAULTY_DEFAULT` 只把非法态默认恢复改为保持。
- `formal/onehot_formal.sv`：断言、假设和覆盖点。
- `formal/good.sby`：正常轨迹的 12 拍 BMC 与 k-induction，含 onehot0 和恢复断言。
- `formal/witness.sby`：带任意异常编码注入的好版/故障版 BMC、归纳及 cover。
- `tb/tb_onehot_fsm.sv`：合法轨迹与 000/011/101/110/111 五个定向异常值。
- `synth/stat_wrappers.sv`：显式实例化 `STATE_W=3` 和 `STATE_W=5` 的统计顶层。
- `run.sh`：运行全部实验并核对状态、原始退出码、精确断言和反例文件。
- `results/`：原始日志、VCD 与 Yosys witness；不含编译产物。

FORMAL 编译才会加入 `inject_valid/inject_state/state_obs`。注入口用于把任意非法编码送进状态寄存器，不属于正常综合设计；正常基线另外假设注入关闭且首拍复位。见证任务没有假设注入值必须合法，也没有用约束删掉异常状态。

## 复现

需要 Yosys、SymbiYosys、Z3、Icarus Verilog 和 Bash。确保 `sby`、`yosys-smtbmc`、`z3`、`iverilog`、`vvp` 在 PATH 中，然后执行：

```bash
make run
```

也可以直接运行 `./run.sh`。脚本最终退出码为 0 表示：好版检查通过，故障版以预期方式和预期断言失败，两个 cover 都被到达，综合统计完成。故障版自身并不是“通过”：其仿真原始退出码为 1，两个 SymbiYosys 故障任务原始退出码均为 2。

## 本次结果

| 项目 | 原始结果 |
|---|---|
| 好版定向仿真 | 9/9 通过，退出码 0 |
| 故障版定向仿真 | 4/9 通过、5 个非法值全部诊断，退出码 1 |
| 正常 BMC / k-induction | PASS / PASS，深度 12 |
| 注入好版 BMC / k-induction | PASS / PASS，深度 12 |
| 注入故障版 BMC / k-induction | FAIL / FAIL，均命中 `a_default_recovery`，退出码 2 |
| cover | 多热注入在 step 2 到达，全零恢复在 step 3 到达 |
| `STATE_W=3` 展开 / 综合 | `$dff_3` / 3 个 `$_DFF_P_`，总计 20 cells |
| `STATE_W=5` 展开 / 综合 | `$dff_5` / 3 个 `$_DFF_P_`，总计 20 cells |

5 位版本在完整综合后只保留 3 位，是因为本例高两位只参与非法编码判定，所有相关分支的下一态高位均为 0，输出也不直接观察它们。这是当前 RTL 与 Yosys 通用优化的结果，不是工艺映射面积或一般编码定律。

关键记录：

- `results/normal.log`、`results/faulty.log`：仿真原始输出。
- `results/bmc.log`、`results/prove.log`：正常形式化检查。
- `results/good_bmc.log`、`results/good_prove.log`：注入模型好版检查。
- `results/faulty_bmc.log`、`results/faulty_prove.log`：故障反例与原始状态。
- `results/faulty_bmc_trace.vcd`、`results/faulty_induction_trace.vcd`：反例波形。
- `results/cover.log`、`results/cover_trace*.vcd`：覆盖证据。
- `results/elab_w*.log`、`results/stat_w*.log`：展开与综合统计。
