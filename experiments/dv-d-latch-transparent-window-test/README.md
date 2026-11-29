# D 锁存器透明窗时间戳自检

**对应教程**：https://geek-doc.cn/chip-design/verification/dv-d-latch-transparent-window-test.html（教程上线后生效）

这个最小实验比较三种输入变化：使能有效时改变 D、使能关闭后改变 D，以及关闭边界前后 1 ns 改变 D。testbench 不只比较 Q 的电平，还检查最近一次 Q 事件的仿真时间和累计事件数，避免把“末值碰巧相同”当成透明窗验证。

## 文件

- `d_latch.sv`：高电平使能 D 锁存器；定义 `BUG_ALWAYS_TRANSPARENT` 后切换为忽略使能的故障模型。
- `tb_d_latch.sv`：11 个定向检查点，记录 Q 的事件时间戳，并生成 VCD。
- `Makefile`：分别编译和运行正常版、故障版，保留真实退出码。
- `results/`：本次运行的正常日志、故障日志、汇总日志和两份 VCD。

## 复现

需要 Icarus Verilog 13.0 和支持 Bash、Make 的环境：

```bash
make run
```

正常模型应打印 `TEST_PASS checks=11 errors=0` 并返回 0。故障模型忽略 `en`，应在关闭后的 D 变化等 5 个检查点失败，打印 `TEST_FAIL checks=11 errors=5`，原始 `vvp` 返回 1。`make fault` 把这个非零退出码和 `TEST_FAIL` 视为“故障被捕获”，所以完整 `make run` 在正常版通过且故障版确实失败时返回 0。

也可单独运行：

```bash
make normal
make fault
```

`results/normal.vcd` 与 `results/fault.vcd` 可用 GTKWave 等工具打开。时间单位是 `1ns/1ps`；边界附近的 1 ns 间隔只是定向激励坐标，不是任何工艺库的建立或保持时间。

## 结论边界

本实验验证的是这份零延迟 RTL 模型在指定激励下的功能语义。它没有运行标准单元时序检查、SDF 反标或硬件测量，不能据此推断真实器件在关闭沿同刻变化 D 的模拟行为、亚稳态概率或时序裕量。
