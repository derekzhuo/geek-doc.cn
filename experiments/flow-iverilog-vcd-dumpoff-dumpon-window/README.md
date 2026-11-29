# Icarus Verilog VCD 记录窗口实验

**对应教程**：https://geek-doc.cn/eda/flow-iverilog-vcd-dumpoff-dumpon-window.html

这个最小实验用同步计数器和 `valid/ready` 握手验证 `$dumpoff/$dumpon` 的时间窗行为。三个窗口分别覆盖下一次事务之前、等待握手的事务中间，以及复位施加并释放之后。解析器直接读取 VCD，不用查看器的人工观察代替断言。

## 环境与复现

实测环境为 macOS、Icarus Verilog 13.0 (stable) (v13_0)，解析器只依赖 Python 3 标准库。

```bash
make run
```

`run.sh` 依次打印版本、编译命令、运行命令、解析命令和各阶段退出码。VCD 写到 `build/window.vcd`，同时复制到 `results/window.vcd`。

## 文件

- `handshake_counter.v`：仅在 `valid && ready` 时递增的 8 位计数器，同步高有效复位。
- `tb_window.v`：确定性激励、三段记录窗口、每个上升沿后 1ps 的参考采样。
- `parse_vcd.py`：解析信号标识、时间戳和 `$dumpon` 块，并与最近一次参考状态比较。
- `results/run.log`：完整命令和退出码。
- `results/sim.log`：testbench 参考状态及窗口标记。
- `results/parse.log`：三个窗口的自动检查结果。
- `results/window.vcd`：本次真实生成的 VCD。

## 本次结果

| 窗口 | 关闭到恢复 | 窗口内部时间戳 | 关闭前计数 | 恢复首值计数 | 结果 |
|---|---:|---:|---:|---:|---|
| 事务前 | 41000～51000ps | 0 | 1 | 2 | MATCH |
| 事务中 | 71000～91000ps | 0 | 2 | 3 | MATCH |
| 复位后 | 111000～131000ps | 0 | 4 | 0 | MATCH |

编译、仿真和解析退出码均为 0。解析末行是 `VCD_CHECK PASS all_windows_empty_inside all_resume_values_match`。这些结论只对应所附激励和 Icarus Verilog 13.0，不外推为其他模拟器的保证。
