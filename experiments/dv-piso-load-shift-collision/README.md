# PISO 装载与移位冲突验证

**对应教程**：https://geek-doc.cn/chip-design/verification/dv-piso-load-shift-collision.html（上线后生效）

固定 8 位 PISO（并转串）发送器的可复现实验。正常 RTL 与空载误启动故障版共享同一份接口向量，Python 参考模型只读取输入向量和自己的历史，不读取 DUT 内部状态。

## 接口契约

- 时钟上升沿采样，低有效同步复位优先于其他控制。
- `load` 优先于 `shift`；两者同拍时只装载，不额外消耗第一位。
- MSB 先发。装载沿之后，`parallel_in[7]` 已出现在 `serial_out`，`valid=1`。
- 之后每次有效 `shift` 推出下一位；共需 7 次移位才能得到完整 8 位。
- 末位出现后 `valid` 保持为 1，空闲不移位也保持。末位后的第一次 `shift` 只关闭 `valid`，不改变 `serial_out`；之后空载移位应被忽略。
- 帧中再次 `load` 会放弃旧进度并立即开始新帧。

## 验证内容

`gen_vectors.py` 生成 297 拍定向历史，包括：

- 空载下四种 `load/shift` 组合；
- 8 个发送位索引与四种控制组合的 32 项笛卡尔积；
- `0xA6` 同拍装载移位、末位保持和两次额外移位；
- `0x81` 末位空闲保持、`0xF0` 完整发送、完整帧后重载为 `0x3C`；
- 复位后的连续四次空载移位。

每拍由 Python 离线检查器比较正常版的 `serial_out` 和 `valid`，共 594 项检查。cocotb 另以独立的逐拍参考模型复跑同一组向量，检查32项矩阵及四个完整帧的位数和首末拍。故障版允许空载 `shift` 拉起 `valid`，检查器应原始退出 1；`audit.py` 只在首错为第 4 拍、七条完整诊断全部一致、错误总数恰为 7 时通过外层复现。

这里的“穷举”仅指固定位索引上的四种控制组合，不代表遍历全部并行数据、全部控制历史或任意位宽。

## 运行

需要 Icarus Verilog、Python 3.13 和 cocotb 2.1.0。创建虚拟环境后运行完整实验：

```bash
python3.13 -m venv .venv
.venv/bin/python -m pip install cocotb==2.1.0
make run
```

该命令保存完整标准输出到 `logs/run1.log`。正常检查失败会直接停止；故障检查器非零退出是预期现象，外层仍须通过精确签名审计才返回成功。

```bash
make clean
```

只删除临时 `build/`。向量、仿真 TRACE、参考检查日志与完整运行输出保留在 `logs/`。

## 文件

- `rtl/piso_load_shift.sv`：正常与故障共用的参数化 RTL。
- `tb/tb_piso_load_shift.sv`：双实例驱动与 TRACE 记录。
- `gen_vectors.py`：确定性接口向量生成器。
- `reference_check.py`：独立参考模型、逐拍比较与帧边界检查。
- `test_cocotb.py`：cocotb独立参考模型、32项矩阵和完整帧事件检查。
- `audit.py`：固定故障首错、全部诊断、总数和退出码。
- `logs/run1.log`：一次成功复现的完整原始标准输出。
