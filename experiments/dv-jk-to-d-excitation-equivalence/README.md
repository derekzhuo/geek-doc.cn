# JK 到 D 的激励转换等价实验

**对应教程**：https://geek-doc.cn/chip-design/verification/dv-jk-to-d-excitation-equivalence.html

用 Icarus Verilog 穷举当前状态、目标 D 与满足目标次态的合法 JK 组合，核对转换方程、直接 JK 次态和 D 触发器次态。实验同时注入错误转换，再以相同向量恢复正确实现。

## 运行

需要 `iverilog` 与 `vvp`，在本目录执行：

```bash
make run
```

脚本依次运行正常、故障和恢复三组，核验 40 项检查、故障退出码与 CSV 内容。原始日志和 CSV 保存在 `results/`。

这里证明的是指定功能模型下的穷举等价，不覆盖时序、功耗或物理实现等价。
