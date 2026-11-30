# always_comb 敏感列表与函数引用实验

**对应教程**：https://geek-doc.cn/chip-design/verification/dv-always-comb-sensitivity-function.html（上线后生效）。

本目录用同一组激励比较显式敏感列表、`always @*` 与 `always_comb`。三个过程都调用读取模块级 `bias` 的函数；`bias` 不是函数形参。testbench 使用声明初始化固定 `a=0、b=0、bias=X`，避免在 time 0 额外制造输入事件，再依次改变 `bias`、`a` 和 `b`。

## 运行

需要 Icarus Verilog 与 Verilator。在本目录执行：

```bash
make run
```

原始故障版有 15 项四态输出检查，其中两次单独改变 `bias` 时，显式列表和 `@*` 各失败一次，共 4 项失败，`vvp` 返回 1。定义 `FIX_SENSITIVITY` 后，显式列表加入 `bias`，通配符版本改用 `always_comb`；同一组 15 项检查全部通过，`vvp` 返回 0。

`lint_missing.sv` 是独立的显式列表漏项模块。当前 Verilator 5.054 对故障版与修复版 lint 都返回 0，故障版没有 `SENSITIVITY` 诊断；脚本保留这一结果，不用 lint 通过推断敏感列表完整。

`results/` 保存版本信息、故障与恢复的编译/仿真输出，以及两次 lint 原始输出。`run.sh` 展开执行命令并核验退出码、检查计数和 time 0 入口集合：故障版只允许 `always_comb` 启动，恢复版必须增加通配符修复版的入口，避免后续向量通过掩盖零时刻行为变化。全部符合预期才打印 `RUN_PASS`。编译产物写入 `build/`，执行 `make clean` 可删除可重建产物。
