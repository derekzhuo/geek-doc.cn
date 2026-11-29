# 自动售货机找零与出货原子事务验证

**对应教程**：https://geek-doc.cn/chip-design/verification/dv-vending-change-atomic-output.html（教程上线后生效）

这个实验用逐拍期望值验证售货机控制器的完整事务：余额、出货脉冲和找零脉冲必须同时符合规格。故障版本会在每笔正常出货后的下一拍重复拉高 `vend`。

## 规格

- 售价7元，接受1、5、10元面额；余额和找零均为6位无符号数。
- 余额加新硬币不超过63元才接受；达到或超过7元时，同一拍余额归零、出货一次并给出一次找零结果，找零值可以为0。
- 提交状态持续一拍，其中出现的硬币被忽略。
- 同步低有效复位取消尚未提交的事务，清零余额和全部输出。

## 运行

需要 Icarus Verilog 13.0。以下命令从干净构建目录运行正常版和故障版，并保存完整输出：

```bash
set -o pipefail
make clean && make run | tee logs/run1.log
```

正常版应报告79项检查、0项错误、4次出货和4次找零，找零金额合计6元。故障版原始 `vvp` 必须退出1，并报告79项检查中的5项错误、8次出货和4次找零。`run.sh` 只有正常汇总、故障汇总、首个重复脉冲诊断和出货总数全部精确匹配时才返回0。

也可以分别运行：

```bash
mkdir -p build
iverilog -g2012 -Wall -s tb_vending_machine -o build/normal.vvp vending_machine.sv tb_vending_machine.sv
vvp build/normal.vvp
iverilog -g2012 -Wall -DBUG_DUPLICATE_VEND -s tb_vending_machine -o build/fault.vvp vending_machine.sv tb_vending_machine.sv
vvp build/fault.vvp
```

第二条 `vvp` 预期返回非零。`logs/run1.log` 保留一组真实运行结果，`build/` 可由 `make clean` 删除。
