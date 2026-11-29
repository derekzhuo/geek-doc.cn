# Moore 与 Mealy 输出事件对照实验

**对应教程**：https://geek-doc.cn/chip-design/verification/dv-moore-mealy-output-glitch-test.html （教程上线后生效）

本实验对同一组 IDLE/BUSY 状态转移分别实现 Moore 与 Mealy 输出，施加完全相同的时钟、复位、请求和完成序列。测试台记录输入、状态及每次输出变化的时间戳，并按两套事先声明的输出契约逐项检查。

## 复现

环境：macOS 26.5.2 x86_64，Icarus Verilog 13.0 stable。需要 `iverilog`、`vvp`、GNU Make 和 Bash。

```bash
cd experiments/dv-moore-mealy-output-glitch-test
make run
```

`make run` 先运行正常版，要求 `TEST_PASS checks=61 errors=0`；再以 `BUG_MOORE_FOLLOWS_REQ` 构建故障版，把 Moore 输出错误地改为直接跟随 `req`。故障版原始 `vvp` 必须返回 1，并出现以下固定证据：

```bash
CHECK name=moore_event_1_time_ns actual=16 expected=25 verdict=FAIL
CHECK name=moore_event_count actual=10 expected=6 verdict=FAIL
CHECK name=moore_off_edge_events actual=10 expected=0 verdict=FAIL
TEST_FAIL checks=69 errors=16
```

外层脚本逐条匹配这些证据；任一计数、诊断或原始退出码不符都会失败，不会把任意 `TEST_FAIL` 当作预期故障。

## 文件

- `fsm_outputs.sv`：共享状态转移的两种输出实现及故障宏。
- `tb_moore_mealy.sv`：定向激励、输入/状态/输出事件日志和独立期望检查。
- `run.sh`：正常通过与故障证据核验。
- `logs/run1.log`：完整运行记录。
- `logs/normal.log`、`logs/fault.log`：两次原始仿真输出。

所有时间均来自 `1ns/1ps` 零延迟 RTL 仿真。拍间事件只说明逻辑值在时钟有效沿之间变化，不代表物理毛刺宽度、能耗、时序收敛或签核结论。脚本结束会删除 `build/` 编译中间物，保留原始日志。
