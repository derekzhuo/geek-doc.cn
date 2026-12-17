# UBSan 与 RTL 移位语义对照实验

**对应教程**：https://geek-doc.cn/crash/cpp-ubsan-rtl-width-shift-mismatch.html

同一组 8 位移位向量分别送入未修复 C++ 模型、显式位宽模型和 SystemVerilog RTL。未修复模型把 `uint8_t` 零扩展为 `int` 后直接移位；修复模型显式处理移位计数大于等于 8、算术右移符号填充和 8 位截断。UBSan 用来观察无效左移，最终逐字节比较三方结果。

## 环境

- Linux x86_64 / Ubuntu 24.04
- g++ 13.3.0，C++17
- Icarus Verilog 12.0
- Python 3（结果校验）

## 复现

Linux 环境直接执行：

```bash
bash run.sh
```

macOS 已安装 Docker 时，可用同一 Ubuntu 工具链镜像：

```bash
bash docker-run.sh
```

脚本编译两个 C++ 程序和 RTL testbench，运行 26 组定向向量，再由 `verify_results.py` 核对人工预期表、C++/RTL 一致性、未修复模型差异和 UBSan 诊断。成功结尾为：

```text
VERIFY PASS: 26 vectors; fixed C++ and RTL match; naive differs in 10 cases; fixed UBSan clean
```

`results/naive-ubsan.log` 保存未修复模型的诊断和栈，`results/fixed-ubsan.log` 应为空；`results/naive.out`、`results/fixed.out` 与 `results/rtl.out` 保存逐向量输出。x86_64 复现会额外核对本次归档的完整 10 组 naive 差异；其他架构只检查 fixed/RTL 与 UBSan 诊断，因为非法移位的 naive 输出没有可移植保证。`conversion_probe.cpp` 观察 `0x80` 转为有符号 8 位值的本机结果；该转换在 C++17 中属于实现定义行为，不应把本机的 `-128` 当作所有工具链的统一保证。

这组实验只覆盖 `vectors.txt` 中的定向边界和该 8 位 RTL 契约，不是穷举证明，也不代表 UBSan 未报告的程序不存在其他未定义行为。
