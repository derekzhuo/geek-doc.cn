# if/case 优先级与功能等价实验

**对应教程**：https://geek-doc.cn/chip-design/verification/dv-if-case-priority-equivalence.html（上线后生效）

本实验用互斥译码和可重叠请求两组输入，对 if 优先级链、普通有序 case 与带 `parallel_case` 属性的 case 做穷举和 Yosys SAT 比较。独立参考模型采用布尔表达式，不复用待测分支语句。

## 运行

需要 Icarus Verilog 与 Yosys。在本目录执行：

```bash
make run
```

脚本先运行 32 个 RTL 向量，再对三组组合电路做 SAT 比较，生成通用网表并对重叠输入逐个穷举。`overlap_case_parallel` 的综合网表被预期判为失败；去掉平行假设的 `overlap_case_ordered` 在相同 16 个向量下恢复通过。任何工具退出码、反例位置或恢复结果不符合预期，脚本都会以非零状态结束。

`results/` 保存编译、仿真、结构统计、SAT 和恢复复跑的原始输出。
