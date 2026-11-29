# 级联计数器终端使能边界实验

**对应教程**：https://geek-doc.cn/chip-design/verification/dv-cascade-counter-terminal-enable.html

用两个 4 位同步计数器组成模 256 状态，比较正确的同拍进位与提前一拍的故障实现。独立 Node.js 参考逐拍生成期望，并核对正常、故障和恢复三段结果。

## 运行

需要 Icarus Verilog 13.0、Node.js 和 GNU Make：

```bash
make run
```

脚本检查正常、故障、恢复三次原始仿真退出码分别为 `0/1/0`，正常 CSV 与完整期望零差异，故障精确命中预期状态集合，恢复 CSV 与日志和正常版逐字一致。输出写入 `results/`，编译产物写入 `build/`，两类目录均不纳入版本控制。
