# 两级同步器解析时间教学实验

**对应教程**：https://geek-doc.cn/chip-design/verification/dv-two-flop-synchronizer-resolution-time.html （上线后生效）

本目录用 Icarus Verilog 运行一个明确标注的非综合教学模型。首级在捕获后先置为 X，再按事件给定的 2 ns 或 12 ns 延迟解析为采样值；第二级仍按目的时钟采样。该延迟只用于表达“第二级采样前是否已有足够时间”，不代表真实标准单元参数。

运行：

```bash
make run
```

脚本逐项核验 8 个向量、96 个四态比较及分类计数。正常配置应全部通过；`BYPASS_SECOND` 故障配置应被 20 项检查捕获；随后恢复第二级并以相同向量再跑 96 项，全部通过。脚本同时检查故障仿真的原始非零退出状态。`results/run.log` 保存两组完整输出，`results/normal.vcd` 保存正常组波形。

修改 `run_vector` 的相位、目标值或解析延迟可扩展定向实验。这里的 X 计数、事件比例和延迟均不能换算为物理失效率或 MTBF。
