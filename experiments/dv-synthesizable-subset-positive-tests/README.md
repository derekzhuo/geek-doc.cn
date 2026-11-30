# 可综合语句正向测试实验

**对应教程**：https://geek-doc.cn/chip-design/verification/dv-synthesizable-subset-positive-tests.html

用 Icarus Verilog 和 Yosys 检查四组最小 RTL：组合优先编码器、同步计数器、generate 奇偶校验链和固定深度单口存储器。每组正向例都运行 RTL 自检、综合和通用网表自检；负向例检查精确退出码和诊断，最后在恢复例通过后复跑，确认原失败仍可复现。

## 运行

需要 `iverilog`、`vvp`、`yosys` 和 Bash。在本目录执行：

```bash
make run
```

脚本自身退出 0 表示：四个 RTL 自检通过、四次综合成功、四个网表自检通过、八个负向综合步骤均以退出码 1 和指定诊断失败。任何意外成功、诊断不匹配或功能比较失败都会令脚本非零退出。

## 文件

- `comb_priority.v` / `comb_event.v`：组合 casez 正向例与过程内事件控制负向例。
- `seq_counter.v` / `seq_dual_edge.v`：单边沿同步时序正向例与双边沿过程负向例。
- `gen_parity.v` / `gen_runtime_if.v`：静态 generate 正向例与运行时信号作 generate 条件的负向例。
- `mem_single_port.v` / `mem_dynamic.v`：固定深度存储器正向例与动态 unpacked array 负向例。
- `tb_*.v`：独立常量表或定向期望值，不调用 DUT 内部函数复算结果。
- `results/`：工具版本、编译、仿真、综合与恢复复跑日志，以及生成的通用网表。执行 `make clean` 可删除运行产物。

综合只到 Yosys 通用门级网表，没有映射到特定 FPGA 或 ASIC 工艺库。结论绑定实验记录中的工具版本，不代表其他综合器或语言模式具有相同支持范围。
