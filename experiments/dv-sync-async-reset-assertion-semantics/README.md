# 同步与异步复位的断言和释放对照实验

**对应教程**：https://geek-doc.cn/chip-design/verification/dv-sync-async-reset-assertion-semantics.html （上线后生效）

本目录用同一份时钟、数据和复位历史驱动同步复位 DFF 与异步复位 DFF。断言偏移和释放偏移是两个独立变量，分别取时钟沿前后 2 ns，组成四种组合。自检逐项比较进入复位、重新采样数据以及关键观察点的值和时刻。

## 运行

```bash
make run
```

也可以直接执行 `./run.sh`。正常仿真必须返回 0；故障版去掉异步复位 DFF 敏感列表中的 `negedge rst_n`，其原始 `vvp` 必须非零返回，外层脚本确认这一预期失败后整体返回 0。

## 文件

- `reset_duts.sv`：两个仅复位语义不同的 DUT，数据通路均使用非阻塞赋值。
- `tb_reset_assertion.sv`：四相位激励、事件时间戳与 48 项自检。
- `run.sh`：正常与故障仿真；通过 `PIPESTATUS` 保留原始 `vvp` 状态。
- `results/normal.log`：正常仿真的原始输出。
- `results/fault.log`：故障仿真的原始输出，包含非零退出前的失败诊断。
- `results/run1.log`：完整外层运行记录，含两个原始退出码。

时间单位为 1 ns、精度为 1 ps。该零延迟 RTL 实验只验证数字事件语义，不测量模拟亚稳态，也不进行 recovery/removal 静态时序分析。
