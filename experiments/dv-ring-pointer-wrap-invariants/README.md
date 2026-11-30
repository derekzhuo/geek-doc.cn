# 环形指针回绕不变量实验

**对应教程**：https://geek-doc.cn/chip-design/verification/dv-ring-pointer-wrap-invariants.html（上线后生效）

这个实验把位置指针的模 10 回绕与序号的模 32 回绕分开检查。Python 只根据复位、写使能、读使能生成期望，不读取 RTL 输出推进状态；Testbench 逐拍比较两个位置、两个序号，并检查序号差。Yosys 对位置范围和模序号单步性质执行 40 拍有界证明与时序归纳证明。故障注入让写指针从 9 变成 10，原始仿真必须返回 1，Yosys 必须给出反例，外层核对首错拍号和精确错误数后才通过。

## 环境与运行

需要 Python 3、Icarus Verilog 和 Yosys。进入本目录执行：

```bash
python3 run.py
```

脚本生成 `build/vectors.txt`，依次运行正常仿真、Yosys 有界证明、Yosys 时序归纳、故障仿真和故障有界证明。`build/` 是可重建中间目录；完整标准输出保存在 `logs/run1.log`。正常仿真为 73 拍、零错误；故障仿真为 73 拍中 63 拍失败，首错为第 10 拍写指针 10。

## 文件

- `ring_pair.sv`：DEPTH=10、SEQ_W=5 的读写位置与序号。
- `formal_ring_pair.sv`：两个位置范围断言和两个模序号单步断言。
- `tb_ring_pair.sv`：读取预生成期望、驱动接口并逐拍比较。
- `run.py`：独立期望模型、工具调用和精确反例检查。
- `logs/run1.log`：完整运行输出。

时序归纳从全零初始状态开始，输入除时钟外不受约束。它证明所列位置范围和复位后模序号单步性质，不证明序号差有上界，也不讨论任何缓冲区占用或空满条件。
