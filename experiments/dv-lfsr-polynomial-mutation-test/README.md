# 4 位 LFSR 多项式变异与全初态吸引环验证

**对应教程**：https://geek-doc.cn/chip-design/verification/dv-lfsr-polynomial-mutation-test.html（上线后生效）

本实验比较两个右移 Fibonacci LFSR 的全部状态分区。`primitive` 使用 `x^4+x^3+1`，反馈为 `q[3]^q[0]`；`nonprimitive` 使用 `x^4+x^3+x^2+1=(x+1)(x^3+x+1)`，反馈为 `q[3]^q[2]^q[0]`。每个配置都穷举 16 个初态，记录逐拍状态、首次重复、暂态、周期、环 ID、访问集合和环成员。

## 复现

需要 Icarus Verilog、Node.js、GNU Make 和 Bash。基本复现不需要 Python。

```bash
cd experiments/dv-lfsr-polynomial-mutation-test
make run
```

`make_reference.mjs` 从多项式次数表独立生成参考状态和元数据，不读取 RTL 表达式。SystemVerilog testbench 把每个初态的 RTL 序列与这些参考逐状态比较。`verify.mjs` 再独立重算全部轨迹、环分区、日志和 CSV，检查总状态数、重复初态、空输出和汇总计数。

组合入口依次执行：

1. 正常版比较两个配置，原始 `vvp` 退出 0。
2. 定义 `BUG_INSERT_Q2_TAP`，只把待测本原反馈错接为 `q[3]^q[2]^q[0]`；参考仍为本原多项式，原始 `vvp` 必须退出 1，并产生 154 项精确分歧。
3. 去掉故障宏，以相同初态和参考恢复复跑，退出 0；完整日志、初态 CSV 和环 CSV 均与正常版逐字相同。

三段完整期望输出保存在 `expected/`，实际文本结果保存在 `results/`。脚本比较完整期望日志，不只搜索 `PASS`。编译文件写入 `build/`，退出时清理。

## 本次结果

| 反馈 | 非零环 ID | 周期 | 成员数 | 状态集合位图 |
|---|---:|---:|---:|---|
| `q[3]^q[0]` | 1 | 15 | 15 | `fffe` |
| `q[3]^q[2]^q[0]` | 1 | 7 | 7 | `1966` |
| `q[3]^q[2]^q[0]` | 3 | 7 | 7 | `6698` |
| `q[3]^q[2]^q[0]` | 15 | 1 | 1 | `8000` |

两个配置的全零初态都形成独立的 1 状态自环。本文两个反馈均含 `q[0]`，转移可逆，因此实测全部非零初态暂态均为 0；这不是对所有 LFSR 的普遍假设。

正常版共比较 358 个状态采样和 192 项初态元数据，零分歧。本原性结论仅限这里的 4 位位宽、右移方向和状态编号；结果不证明任意宽度、其他结构或输出比特的统计随机性。

## 可选绘图

绘图需要 Python 3 与 matplotlib，不参与基本 `make run`：

```bash
python3 plot_rings.py --output rings.svg
```

脚本只读取正常段的 `results/normal-seeds.csv` 和 `results/normal-rings.csv`，不内置绘图数值，并核验每个配置的非零状态总数为 15。
