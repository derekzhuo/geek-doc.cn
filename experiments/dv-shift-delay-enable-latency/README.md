# 移位延时线拍数：使能、旁路与复位下的事务年龄

**对应教程**：https://geek-doc.cn/chip-design/verification/dv-shift-delay-enable-latency.html （上线后生效）

这个四级移位延时线实验把墙钟拍年龄与有效使能年龄分开核对。输入事务携带序号和出生拍，参考模型只读取接口记录，不访问 RTL 内部状态。

## 接口语义

- 普通路径只有在 `en=1` 的上升沿移位，四级链在第 4 个有效使能拍输出。
- `en=0` 冻结整条链；墙钟拍继续增加，有效使能年龄不变。
- `bypass=1` 在观察拍直接输出当前输入并清空链内历史，事务年龄为 0。
- `rst_n=0` 清空数据和有效位，输出无效。

## 运行

需要 Icarus Verilog 与 Python 3（仅标准库）：

```bash
make run
```

正常仿真必须零错误。故障版通过 `BUG_IGNORE_ENABLE` 让链在暂停拍也移动，检查器必须返回 1；外层脚本还要求固定首错诊断与精确错误数同时匹配，不能把任意异常当作故障检出。

## 文件

- `shift_delay_line.sv`：正常 RTL 与受控故障宏。
- `tb_shift_delay_line.sv`：读取向量并输出逐拍接口事务。
- `gen_vectors.py` / `vectors.txt`：44 拍确定性激励及其生成器。
- `check_trace.py`：独立 Python 参考模型，核对值、墙钟年龄、有效使能年龄和输出顺序。
- `run.sh`：正常与故障回归及退出语义检查。
- `logs/`：本次运行的原始轨迹、检查输出和完整回归记录。

执行 `make clean` 可删除编译产物和日志。
