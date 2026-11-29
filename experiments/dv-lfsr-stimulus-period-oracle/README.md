# 4 位 LFSR 的周期、状态集合与首次重复自检

**对应教程**：https://geek-doc.cn/chip-design/verification/dv-lfsr-stimulus-period-oracle.html

这个实验固定右移方向与初态，比较两组反馈抽头，并加入全零锁定和缺失抽头故障。Testbench 保存完整状态历史，首次遇到任意旧状态时停止，分别报告重复位置、暂态、循环长度、状态位图和覆盖率；它不是只检查第 15 拍输出。

## 复现

需要 `iverilog`、`vvp`、GNU Make 和 Bash。

```bash
cd experiments/dv-lfsr-stimulus-period-oracle
make run
```

`run.sh` 在 `build/` 目录编译，退出时自动清理编译产物。三个正常场景依次为 `max`、`alt`、`zero`，原始输出与执行命令写入 `logs/normal.log`。随后用 `BUG_DROP_Q3_TAP` 编译故障版，原始 `vvp` 必须非零退出；脚本精确匹配首次重复诊断、状态位图诊断、汇总行和 `TEST_FAIL scenario=max errors=6` 后才返回 0，故障输出写入 `logs/fault.log`。

也可以逐条运行：

```bash
mkdir -p build
iverilog -g2012 -Wall -s tb_lfsr4 -o build/normal.vvp lfsr4.sv tb_lfsr4.sv
vvp build/normal.vvp +SCENARIO=max
vvp build/normal.vvp +SCENARIO=alt
vvp build/normal.vvp +SCENARIO=zero
iverilog -g2012 -Wall -DBUG_DROP_Q3_TAP -s tb_lfsr4 -o build/fault.vvp lfsr4.sv tb_lfsr4.sv
vvp build/fault.vvp +SCENARIO=max
rm -rf build
```

最后一条故障仿真应返回非零，这是预期结果；单独运行它时 shell 会显示非零状态。

## 状态约定

- 位序固定为 `q[3:0]`，`q[0]` 移出，反馈写入 `q[3]`。
- 主配置反馈为 `q[3] ^ q[0]`，初态为 `4'b0011`。
- 对照配置只把反馈改为 `q[3] ^ q[1]`，初态和移位方向不变。
- 全零场景使用主配置反馈和 `4'b0000` 初态。
- 故障版只把主配置反馈改成 `q[0]`，其余激励与期望不变。
- 历史索引从复位后的初态 `step=0` 开始；首次重复发生在 `step=r`、匹配旧索引 `step=o` 时，循环长度为 `r-o`，暂态长度为 `o`，首次重复前的不同状态数为 `r`。

## 本次结果

| 场景 | 首次重复 | 旧状态索引 | 循环长度 | 不同状态数 | 状态位图 |
|---|---:|---:|---:|---:|---|
| 主配置 | 15 | 0 | 15 | 15 | `fffe` |
| 对照抽头 | 8 | 1 | 7 | 8 | `5aac` |
| 全零锁定 | 1 | 0 | 1 | 1 | `0001` |
| 缺失 `q[3]` 抽头故障 | 4 | 0 | 4 | 4 | `1248` |

主配置的非零状态覆盖为 100%，对照配置为 53.3%（日志采用整数千分比 533），全零场景为 0。这里的“覆盖”只指这个 4 位状态寄存器在定向运行中出现过的编码，不代表协议覆盖或功能覆盖。
