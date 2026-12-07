# Icarus Verilog VCD 层次筛选实验

**对应教程**：https://geek-doc.cn/eda/flow-iverilog-vcd-scope-select.html

同一个带时钟、valid/ready 握手、计数器与小状态机的设计，跑同一组约 2000 拍的确定性激励，只改 `$dumpvars` 的层次与深度参数，对照三档 VCD 的记录信号数与文件字节数：

| 档位 | dump 调用 | 含义 |
|---|---|---|
| full | `$dumpvars(0, tb)` | 从 testbench 根递归记录全部层次 |
| dut | `$dumpvars(0, tb.u_dut)` | 只记录 DUT 子树，TB 层激励信号不进文件 |
| single | `$dumpvars(1, tb.u_dut.regA)` | 只记录单个寄存器 regA |

## 环境与复现

实测在容器镜像 `geek-eda:0.4-flow` 内完成，工具版本为 Icarus Verilog 12.0 (stable)，解析器只依赖 Python 3 标准库。本机装有 Icarus Verilog 时也可直接运行：

```bash
make run
```

容器内运行：

```bash
docker run --rm -v "$PWD":/work -w /work geek-eda:0.4-flow make run
```

## 文件

- `rtl/dut.v`：握手计数 DUT，含 8 位 count/regA/regB、2 位状态机与一级子模块 `sub_reg`。
- `tb/stim.vh`：三个 testbench 共用的时钟、复位与 2000 拍确定性激励。
- `tb/tb_full.v`、`tb/tb_dut.v`、`tb/tb_single.v`：仅 dump 范围不同的三个顶层。
- `parse_vcd.py`：解析 `$scope/$var` 与值变化，核对信号清单、时间戳单调性和关键寄存器终值。
- `run.sh`：编译、仿真、计数 `$var` 行数、统计字节数并汇总。
- `results/`：版本、各档仿真输出、计数结果与解析结论（VCD 本身按仓库规则不入库）。

## 本次结果（2026-12-08，Icarus Verilog 12.0）

| 档位 | `$var` 行数 | 唯一信号 id | VCD 字节数 | 时间戳数 |
|---|---:|---:|---:|---:|
| full | 27 | 18 | 154613 | 4015 |
| dut | 16 | 12 | 95517 | 4015 |
| single | 1 | 1 | 13920 | 668 |

三档 VCD 均可被解析；full 与 dut 档的 count/state/regA/regB 终值与仿真参考行 `SIM_FINISH` 完全一致，single 档 regA 终值同样一致，说明筛选后关键状态仍可判读。`$var` 行数大于唯一 id 数，是因为端口与连线在层次边界复用同一标识符、产生多个别名声明。
