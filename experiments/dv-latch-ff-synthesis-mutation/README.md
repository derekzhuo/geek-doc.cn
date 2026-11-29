# 锁存器与触发器综合识别变异实验

**对应教程**：https://geek-doc.cn/chip-design/verification/dv-latch-ff-synthesis-mutation.html

三个正确模块分别是完整赋值组合逻辑、不完整赋值电平敏感锁存器和 `posedge clk` 触发器；故障模块把锁存器敏感表错误地写成 `posedge en`。

```bash
bash run.sh
```

脚本逐项检查工具退出码、Yosys `proc; stat` 的单元计数、锁存推断日志、八个定向检查点，以及故障返回 1 和恢复后全过。正常、故障、恢复三份完整仿真日志分别与 `expected/` 基准逐字比较，正常与恢复还必须完全一致；故障基准固定只有 ID 3、4、5、7、8 失败且共 5 项错误。原始输出写入 `results/`，可执行文件写入 `build/`。
