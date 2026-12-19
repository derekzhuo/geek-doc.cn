# Mini-RV 可综合 Verilog 预备实验

**对应教程**：https://geek-doc.cn/chip-design/kits/rv-prereq-synthesizable-verilog.html

这里是寄存器堆、ALU、译码器等部件之前的写法练习，只包含小型组合、时序、位宽、符号扩展和存储器示例，不包含 RISC-V 寄存器堆、ALU、译码器、PC 或 CPU 顶层。

## 环境

- Icarus Verilog 13.0
- Verilator 5.054
- GNU Make 3.81

版本以 `results/environment.log` 的实测记录为准。

## 正常实验

在本目录执行：

```bash
make clean
make test
make lint
```

`make test` 编译 `src/` 中的六个预备模块并运行自检平台，覆盖组合默认赋值、加法进位、正负立即数扩展、异步复位、寄存器保持、非阻塞更新和存储器写入读回。通过时输出：

```text
prereq_good_tb: ALL TESTS PASSED
```

`make lint` 对每个设计文件执行 `verilator --lint-only --Wall`。本次运行没有警告或错误，退出码为 0。

## 反例实验

```bash
make probe
```

该命令依次运行五个故意有问题的例子，并把每个工具的完整输出写入 `results/`：

| 用例 | 预期现象 | 本次单独执行退出码 |
|---|---|---:|
| `lint_latch` | `LATCH`，组合块路径未全部赋值 | 1 |
| `lint_multidriver` | `MULTIDRIVENPROC`，两个 always 块写同一信号 | 1 |
| `lint_blocking` | `BLKSEQ`，时序块使用阻塞赋值 | 1 |
| `sim_blocking` | 第二拍 `q2=55`，而预期为上一拍的 `aa` | 1 |
| `sim_width_sign` | `15+1` 得到 0；`fff` 零扩展得到 `00000fff` | 1 |

`make probe` 会检查每个用例是否确实以非零状态失败并出现预期诊断；五项都符合时，probe 自身退出码为 0。这里的 0 表示“反例验证符合预期”，不表示错误 RTL 通过了检查。

## 目录

```text
src/      通过测试与 lint 的预备写法
tests/    正常自检和两个失败仿真的测试平台
bad/      故意错误的五个设计文件
scripts/  反例执行与诊断检查
results/  真实命令输出和退出码
```

仿真产物写入 `build/`，不纳入版本库。
