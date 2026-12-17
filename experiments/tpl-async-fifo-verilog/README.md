# 异步 FIFO 可复用 Verilog 模板（格雷码指针 + 两级同步器）

**对应教程**：https://geek-doc.cn/chip-design/beginner/tpl-async-fifo-verilog.html

参数化（位宽 / 深度，深度必须为 2 的幂）的异步 FIFO：格雷码指针跨时钟同步、两级同步器、满/空标志格雷码比较法（寄存量输出，Cummings 风格）。

## 文件

- `async_fifo.v` — 模板本体，参数 `WIDTH` / `DEPTH` / `AW`，仿真开始时检查合法参数域
- `tb_async_fifo.v` — 可覆盖参数的测试平台：写满判满 → 读空判空 → 双时钟并发随机读写 + 记分板数据一致性校验
- `run_matrix.sh` — 遍历九组位宽/深度组合及 `WIDTH=1`、`DEPTH=256` 两个边界配置，并核对三组非法配置的具体拒绝原因；输出同时写入 `results/matrix.log`
- `results/matrix.log` — 2026-12-18 在 Icarus Verilog 13.0 下的实际矩阵输出

## 复现

```bash
# 静态检查（Verilator 5.020，本实验在 geek-eda:0.2 docker 镜像中运行）
verilator --lint-only -Wall async_fifo.v

# 仿真（Icarus Verilog 13.0）
iverilog -g2012 -o tb_async_fifo.vvp tb_async_fifo.v async_fifo.v
vvp tb_async_fifo.vvp
# 期望输出结尾：== TEST PASSED: 0 errors ==
```

测试平台里写时钟 100 MHz、读时钟约 71.4 MHz，读写使能各按 2/3 概率随机，验证跨时钟并发下的数据完整性。

运行参数矩阵：

```bash
./run_matrix.sh
```

每组合法配置完成相同的三个阶段和八项显式检查，写满、读空后会核对实际读写笔数等于 `DEPTH`；读写数据由循环使用 `DEPTH` 个槽位的独立队列逐项对拍。矩阵中的随机段只有 120 个写时钟周期和 120 个读时钟周期，不等同于完整随机回归，也不提供亚稳态 MTBF 结论。`DEPTH` 必须是不小于 4 的 2 次幂，`AW` 必须等于 `$clog2(DEPTH)`。`$fatal` 只在能够完成编译展开的仿真中检查参数，lint 不会执行这些运行时检查；`DEPTH=0/1/2` 或过小的 `AW` 可能先在编译展开阶段失败。参数扫描应在生成例化参数时预检查，并以各工具的实际诊断为准；这些检查不能替代综合参数检查与 CDC 签核。
