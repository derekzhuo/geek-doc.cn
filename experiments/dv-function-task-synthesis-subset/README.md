# function 与 task 的可综合边界实验

**对应教程**：https://geek-doc.cn/chip-design/verification/dv-function-task-synthesis-subset.html（文档上线后生效）

三个最小例子使用同一个两位模四加法规格，分别检查纯组合 function、含时钟事件控制的 task、无事件控制的输出参数 task。参考真值表逐项写出，不调用待测加法表达式。

## 运行

```bash
make run
```

脚本依次执行 RTL 仿真、Yosys 综合、综合网表复跑，并两次核验时序 task 的预期综合失败。若预期失败意外成功、退出码不符、精确诊断缺失或任何向量失配，脚本返回非零。

## 文件

- `comb_function.v`：纯组合 function。
- `timed_task.v`：task 内等待 `posedge clk` 的仿真例。
- `output_task.v`：去掉事件控制、显式传入输入的可综合修复。
- `reference_sum.vh`：独立列出的 16 项参考真值表。
- `tb_*.sv`：穷举与时序行为 testbench。
- `results/`：工具版本、编译、仿真、综合与复验原始日志。
