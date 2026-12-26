# RISC-V 32×64 寄存器堆 RTL 与随机读写回归

配套主站文章：`soc-qemu/components/riscv-register-file-32x64.md`（旗舰轨 R038）。

本实验实现一个 32 个 64 位通用寄存器的 RISC-V 寄存器堆：2 个异步读端口、1 个同步写端口（2R1W），`x0` 读出恒零、写 `x0` 被忽略；复位策略为**不复位 32×64 存储阵列**，只用 `rst_n` 关闭写路径，并给出与「全阵列复位」变体的综合单元对照。

## 文件清单

| 路径 | 说明 |
|---|---|
| `rtl/riscv_regfile_32x64.v` | 主实现：2R1W、异步读 / 同步写（read-first）、`x0` 恒零、不复位阵列 |
| `rtl/riscv_regfile_32x64_reset_all.v` | 对照变体：复位时清零全部 32×64 阵列，仅用于面积/单元对照 |
| `tb/tb_riscv_regfile.v` | 自校验 TB：x0 写忽略、全寄存器遍历、复位期间写关闭、2000 拍随机 2R1W |
| `results/iverilog-compile.log` | iverilog 13.0 编译日志 |
| `results/iverilog-run.log` | 仿真运行日志，4328 次读检查全过 |
| `results/verilator-lint.log` | Verilator 5.054 `-Wall -Wno-fatal` 零告警 |
| `results/yosys-stat-noreset.log` | Yosys 0.47 主实现 `stat` |
| `results/yosys-stat-resetall.log` | Yosys 0.47 全复位对照 `stat` |

## 复现命令

```bash
cd experiments/riscv-register-file-32x64
iverilog -g2012 -o results/sim.vvp rtl/riscv_regfile_32x64.v tb/tb_riscv_regfile.v
vvp results/sim.vvp
verilator --lint-only -Wall -Wno-fatal --top-module riscv_regfile_32x64 rtl/riscv_regfile_32x64.v
yosys -p "read_verilog rtl/riscv_regfile_32x64.v; hierarchy -top riscv_regfile_32x64; proc; opt; stat"
yosys -p "read_verilog rtl/riscv_regfile_32x64_reset_all.v; hierarchy -top riscv_regfile_32x64_reset_all; proc; opt; stat"
```

## 实测结果（本机 macOS，iverilog 13.0 / Verilator 5.054 / Yosys 0.47）

```text
PHASE x0_ignore: checks=202 err_x0=0
PHASE walk_32: checks=326 err_walk=0
PHASE reset_gate: err_reset=0
PHASE random_2r1w: cycles=2000 checks=4328 err_rand=0
RESULT=PASS (err_x0=0 err_walk=0 err_reset=0 err_rand=0)
```

Yosys 通用 RTL 综合统计：主实现 13 个单元（`$memwr_v2` 1 个），全复位对照 48 个单元（`$memwr_v2` 33 个）。这说明把复位端插进 2048 位阵列会在 RTL 级多出 32 路复位写端口；具体硅片面积与时序收益取决于工艺库与综合约束，本实验不给频率、面积绝对值或功耗数字。

## 语义边界

- 本模块为 **read-first**：异步读组合输出来自当前 `mem`，同拍写在下一时钟沿生效；同拍同址读写的三种语义与旁路选择由 R039 单独讨论。
- 不复位阵列的代价是上电后 `x1~x31` 初值未定义，TB 不对复位后的非 `x0` 寄存器作断言；只有 `x0` 恒零是硬件保证。
- 本实验为功能仿真与通用综合统计，不含 STA、门级仿真或硅后实测。
