# 组合逻辑默认赋值与分支覆盖实验

**对应教程**：https://geek-doc.cn/chip-design/verification/dv-comb-default-assignment-mutation.html（上线后生效）

本实验比较默认值置前、完整 `else`、完整 `case` 三类组合逻辑写法，并加入两个独立故障：`case` 的 `11` 分支漏掉 `y` 赋值，以及默认置前写法在 `10` 分支把异或结果误覆盖为或结果。四份模块共享同一组 16 个穷举输入，参考函数只根据规格计算 `{status,y}`，不读取任何待测内部状态。

## 运行

需要 Yosys、Icarus Verilog 和 Node.js。在本目录执行：

```bash
make run
```

脚本先对四个顶层执行 `read_verilog -sv; hierarchy -check; proc; check; stat`，再运行故障版与恢复版仿真。故障版预期出现 3 个逐向量错误并以原始 `vvp` 退出码 1 结束；同时定义 `FIX_CASE_MISSING` 和 `FIX_DEFAULT_OVERWRITE` 后，恢复版 64 次比较全部通过、退出码为 0。`verify.mjs` 还检查三个故障向量的精确内容，以及六份综合日志中的 `$dlatch` 数量。

## 文件

- `comb_variants.sv`：四种写法与两个可切换修复点。
- `tb_comb_variants.sv`：独立参考函数、16 组穷举输入和四态比较。
- `verify.mjs`：退出码、故障签名、恢复结果与锁存单元断言。
- `results/`：同一次运行的 Yosys、编译、仿真原始输出。

本实验只做 RTL 功能与 Yosys 通用过程转换检查，不执行工艺映射，也不代表门级时序或物理单元结论。
