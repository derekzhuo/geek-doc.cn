# 多驱动 X 定位实验

**对应教程**：https://geek-doc.cn/chip-design/verification/dv-multidriver-x-resolution-debug.html（上线后生效）

本目录用同值、异值、高阻和不同驱动强度向量复现普通 `wire` 的四态解析，比较正常单驱动、双驱动故障与单主恢复结果，并保留 Verilator 的驱动源诊断和两态模型观察。

## 运行

```bash
make run
```

运行会重新生成 `results/`，依次执行：

1. Icarus Verilog 运行正常与恢复各 4 个功能向量，并逐字比较两份 CSV。
2. Icarus Verilog 运行 4 个双驱动故障向量和 17 个解析矩阵向量。
3. Verilator 对合法多驱动 `wire` lint 的零退出码单独留痕；变量版本报告 `MULTIDRIVEN` 与两条赋值源码位置，Icarus 和 Verilator 均拒绝该变量版本。
4. Verilator 两态模型运行同一故障的 4 个输入，仅用于说明两态结果不能证明四态 `X` 消失。
5. 独立 Node.js 校验器按 CSV 逐行重算期望，不采用测试平台汇总计数。
6. 六组负向控制分别验证缺日志、空日志、伪造汇总并删数据、陈旧运行标识、删除单项观察和错误解析期望都会被拒绝。

`results/run_manifest.txt` 中的运行标识出现在每条 CSV 记录中；改动向量后重新执行 `make run` 才能生成一套一致结果。`make clean` 只删除编译中间物，保留结果。
