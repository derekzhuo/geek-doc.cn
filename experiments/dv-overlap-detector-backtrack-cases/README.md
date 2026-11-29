# 1101101 重叠序列检测回退实验

**对应教程**：https://geek-doc.cn/chip-design/verification/dv-overlap-detector-backtrack-cases.html （教程上线后生效）

本实验用同一份96拍输入比较 `1101101` 的重叠与非重叠检测契约。Node参考通过字符串后缀独立计算命中位置和匹配前缀，不读取RTL状态；SystemVerilog testbench逐拍核对两个检测输出和两份前缀进度。

## 运行

需要 Icarus Verilog、Node.js 和 POSIX shell：

```bash
make run
```

正常版有384项字段检查零差异，重叠命中位于 `step=8,11`，非重叠仅在 `step=8`。`BUG_OVERLAP_CLEAR` 把重叠命中后的回退错误改为0，产生4项前缀差异和1项输出差异；三组原始 `vvp` 退出码为 `0/1/0`。恢复组的日志与CSV必须和正常组逐字一致。

## 文件

- `overlap_detector_1101101.sv`：参数化重叠/非重叠检测器。
- `tb_overlap_detector.sv`：96拍激励、逐拍比较与CSV输出。
- `oracle.mjs`：固定种子输入和独立字符串参考。
- `expected.csv`：完整正常期望。
- `expected-fault.diff`：完整故障差异基准。
- `run.sh`：三组仿真、完整差异及恢复比较。

`build/` 和 `results/` 由运行脚本重新生成，不属于源码包。
