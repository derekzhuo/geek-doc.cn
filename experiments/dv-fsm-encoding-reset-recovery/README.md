# FSM 状态编码恢复实验

**对应教程**：https://geek-doc.cn/chip-design/verification/dv-fsm-encoding-reset-recovery.html

用同一组合法转移、同步复位和非法位型注入，比较二进制、独热、格雷三种编码的恢复行为。正常设计要求非法位型在下一个上升沿进入 IDLE；故障编译把 `default` 改为保持当前状态，用来验证测试确实能拒绝“卡在非法态”的实现。

## 文件

- `fsm.sv`：参数化三状态 Moore FSM，同步高有效复位。
- `tb_fsm_recovery.sv`：独立预期、合法路径、RUN/DONE 中复位、全部非法位型注入和逐拍检查。
- `run.sh`：正常、故障和结构辅助检查；只有完整计数与固定诊断匹配才确认预期故障。
- `results/normal.log`：34 项全部通过。
- `results/fault.log`：34 项中 27 项通过、7 项失败，原始 `vvp` 退出码为 1。
- `results/structural.log`：Verilator lint 与 Yosys stat，仅用于结构辅助。
- `results/fsm_recovery.vcd`：正常回归波形。

## 合法与非法位型

| 编码 | IDLE | RUN | DONE | 非法位型 |
|---|---|---|---|---|
| 二进制 | `00` | `01` | `10` | `11` |
| 独热 | `001` | `010` | `100` | `000`、`011`、`101`、`110`、`111` |
| 格雷 | `00` | `01` | `11` | `10` |

恢复规格是本文设计的选择：同步复位在采样上升沿把状态置为 IDLE；`rst=0` 时，任何已列非法位型经 `default` 在下一上升沿进入 IDLE，随后 `busy=0、done=0`。这不是三种编码天然共有的属性，也不要求其他项目都采用同一拍恢复。

## 复现

环境：Icarus Verilog 13.0、Verilator 5.054、Yosys 0.47。在本目录执行：

```bash
./run.sh
```

也可以分开执行：

```bash
make run
make fault
make structural
```

`make fault` 的成功含义是“预期故障被准确识别”。脚本要求原始仿真退出码恰好为 1、总计严格为 `tests=34 passed=27 failed=7`，并逐行匹配七条非法位型诊断；若故障意外通过、诊断缺失或计数变化，脚本自身返回非零。

注入在下降沿后 1 ns 执行 `force`，再隔 1 ns `release`；下一个上升沿更新状态，检查器在该沿后 1 ns 采样，避开与非阻塞赋值同刻竞争。对寄存器 `release` 后，被注入值保持到下一次过程赋值，因此测试观察的正是 `default` 或复位逻辑如何接管，而不是 `release` 自动恢复原值。

结构检查不能替代上述行为测试，也不提供任何工艺面积结论。

清理编译中间物和生成记录：

```bash
make clean
```
