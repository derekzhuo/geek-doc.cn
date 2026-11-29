# 加减计数器换向契约实验

**对应教程**：https://geek-doc.cn/chip-design/verification/dv-updown-counter-direction-switch.html

这个4位计数器实验用同一份49拍输入比较两种边界契约：`wrap` 在0向下到15、在15向上到0；`saturation` 在向外计数时保持边界，但反向计数必须立即离开边界。输入还覆盖连续换向、低使能保持和异步复位优先级。

## 运行

需要 Icarus Verilog 和 Python 3，不需要额外 Python 包。

```bash
make run
```

脚本分别编译并运行正常 wrap、正常 saturation 和故障 saturation。`reference_check.py` 只读取输入向量与各拍输出，不读取DUT内部状态。正常版各执行55项检查；故障版原始检查器退出1，固定报告55项中的2项错误。外层逐字要求第7拍、第30拍诊断和最终计数完全一致，不能把任意失败当作预期故障。

原始运行汇总保存在 `results/run1.log`，三份逐拍输出保存在 `results/*.trace`。执行 `make clean` 可删除编译中间物，保留源码与结果。
