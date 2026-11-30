# 嵌套三目优先级实验

**对应教程**：https://geek-doc.cn/chip-design/verification/dv-nested-ternary-priority-mux.html（上线后生效）

比较嵌套三目、同序 `if...else` 与 `case (1'b1)` 的二态和四态行为。独立参考模型用固定条件表与逐位合并计算期望值；交换两个请求层级制造故障，要求第 26、27、28、29 项精确失配，再恢复原顺序复跑。Yosys 仅对支持的二态组合子集做过程网络检查与等价比较。

## 复现

需要 Icarus Verilog、Yosys 和 Python 3：

```bash
make run
```

原始输出写入 `results/`。结果检查器要求固定运行标识、完整且连续的向量集合和唯一完成记录；脚本还用陈旧、重复、截断三份变异结果验证精确诊断。交换层级故障必须产生第 26、27、28、29 项共四处指定失配，恢复版本必须全部一致。
