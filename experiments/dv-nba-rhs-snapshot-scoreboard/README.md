# 非阻塞赋值 RHS 快照与 scoreboard 采样点

**对应教程**：https://geek-doc.cn/chip-design/verification/dv-nba-rhs-snapshot-scoreboard.html（上线后生效）

本实验用三级寄存器流水展示非阻塞赋值的两个动作：active 区域计算右侧表达式，NBA 区域更新左侧寄存器。六拍输入为 `11、22、33、44、55、66`，RTL 打印每拍 RHS、active 区旧值和 NBA 后新值。

Python 参考模型独立生成激励与期望状态，并逐拍核对正常日志中的 54 个 RHS、旧值和新值字段。SystemVerilog scoreboard 每拍检查三个输出，共 18 项。`+CHECK_ACTIVE` 注入错误采样点，预计 15 项失败且 `vvp` 返回 1；恢复正常采样后同一激励 18 项全过且返回 0。

## 运行

需要 Icarus Verilog 13.0 和 Python 3。

```bash
make run
```

运行顺序为正常、故障、恢复。故障是预期失败，只有原始退出码为 1 且恰好出现 `checks=18 failures=15 sample=active`，外层才认定故障被捕获。完整成功结果为 `RUN_PASS raw_exits=0,1,0`，脚本自身返回 0。

`results/normal.log`、`results/fault.log`、`results/recovery.log` 保存三次原始仿真输出；`results/run.log` 保存完整运行记录。`vectors/` 是参考模型生成的输入与期望状态。
