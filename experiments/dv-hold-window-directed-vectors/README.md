# 保持时间沿后定向扫参

**对应教程**：https://geek-doc.cn/chip-design/verification/dv-hold-window-directed-vectors.html

这个最小实验只改变时钟上升沿之后 D 的变化时刻，用独立参考结果核对沿后监视器。FF 是理想采样教学模型，2000 ps 窗口也是人为设定的测试条件，不代表任何真实器件的保持时间参数。

## 文件

- `teaching_ff.sv`：理想上升沿采样 FF。
- `tb_hold_window.sv`：六个沿后偏移、窗口分类、功能采样检查和 CSV 输出。
- `run.sh`：依次运行正常版、屏蔽 hold 计数的故障版、恢复正确配置的复跑版。
- `results/`：三组 CSV 与日志、退出码记录；编译产物在忽略的 `build/` 中。

## 复现

```bash
make run
```

预期组合为：正常版退出 0，故障版退出 1，正确配置复跑退出 0，且复跑 CSV 与首次正常运行完全一致。故障版只定义 `FAULT_HOLD_BLIND`，激励、参考期望和 FF 均不变；脚本逐行核对正常、故障和复跑 CSV 的六个向量，确认它恰好漏掉前三个窗口内事件并失败。最外层命令只有在上述组合全部满足时才退出 0。

也可以分别执行：

```bash
mkdir -p build results
iverilog -g2012 -Wall -s tb_hold_window -o build/normal.vvp teaching_ff.sv tb_hold_window.sv
vvp build/normal.vvp +csv=results/normal.csv

iverilog -g2012 -Wall -DFAULT_HOLD_BLIND -s tb_hold_window -o build/fault.vvp teaching_ff.sv tb_hold_window.sv
vvp build/fault.vvp +csv=results/fault.csv
```

第二条的非零退出码是反例生效的证据。实验没有扫描沿前偏移，没有实现 setup 检查，也没有使用 SDF、库单元或亚稳态模型。
