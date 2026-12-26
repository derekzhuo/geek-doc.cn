# 比较器与多路选择器树：穷举自校验实验

配套文档：[比较器与多路选择器树：有符号边界、优先级链与平衡 mux 树](/soc-qemu/components/comparator-mux-tree-rtl.md)。

这是本机 `iverilog 12.0` / `Verilator 5.054` 跑出来的 RTL 功能回归与 lint 记录，不是综合后时序或面积实测。

## 目录

- `rtl/comparator_mux_tree.v`：8 位参数化比较器（无符号/补码有符号）+ 固定优先级选择链 + 平衡 mux 树。
- `tb/tb_comparator_mux_tree.v`：穷举 65536 组 8 位输入对，并穷举 16 种 `req` 与 4 种 `sel`。
- `tb/tb_x_probe.v`：X 传播观察（只作仿真语义说明，不作功能断言）。
- `results/`：编译、运行与 lint 原始日志。

## 复现命令

```bash
cd experiments/comparator-mux-tree-rtl
iverilog -g2005 -Wall -o results/sim.vvp rtl/comparator_mux_tree.v tb/tb_comparator_mux_tree.v
vvp results/sim.vvp
verilator --lint-only -Wall -Wno-fatal rtl/comparator_mux_tree.v
iverilog -g2005 -Wall -o results/x_probe.vvp rtl/comparator_mux_tree.v tb/tb_x_probe.v
vvp results/x_probe.vvp
```

## 实测结果（本机 iverilog / Verilator）

- `results/iverilog-run.log`：`comparator_pairs=65536 cmp_err=0 pri_cases=16 pri_err=0 bal_cases=4 bal_err=0`、`RESULT=PASS`。
- `results/verilator-lint.log`：Verilator 5.054 `-Wall -Wno-fatal` 零告警。
- `results/x-probe-run.log`：`req=xx01 sel=x0` 时 `grant_pri=00010001`（`req[0]` 短路掉高位 X），`data_bal=00x100x1`（平衡树第二级 `sel[1]=X` 使两路不同位变 X）。

## 踩坑记录

首版 testbench 在零延时 `for` 循环里直接检查连续赋值输出，得到 `pri_err=16 bal_err=4` 的假失败；给每组激励后加 `#1` 等连续赋值稳定，才让 65536 组比较与 20 组选择都真正生效。这是写组合逻辑自校验 TB 时最容易漏掉的一步。
