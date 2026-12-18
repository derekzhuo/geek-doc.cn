# flow-xsim-force-release-debug

对应教程：https://geek-doc.cn/eda/flow-xsim-force-release-debug.html

用一个带异步复位的寄存器和一条连续赋值线网，观察 Vivado/XSim 2017.4 中
Tcl 强制、撤销、时钟沿和复位之间的关系，并与 Verilog 原生 `force`/`release`
对照。所有观察点都打印仿真时间和当前值，不依赖波形截图。

## 文件

- `force_demo.v`：被测设计，`q` 在时钟上升沿更新，`w` 由 `assign w = driver` 驱动。
- `tb_force_demo.v`：基线测试平台，包含 D、driver、复位和时钟激励。
- `tb_hdl_compare.v`：三组独立实例，比较原生 Verilog `release` 在不同时刻的表现。
- `common.tcl`：统一打印 `EF011_MARKER`，记录时间、复位、D、driver、q、w。
- `baseline.tcl`：不加强制，记录正常采样与复位。
- `wire.tcl`：强制 `w=1`，在 driver 高低变化时保持，再撤销并观察连续赋值恢复。
- `wire-release-high.tcl`：在 driver=1 时撤销，区分恢复当前驱动与恢复强制前旧值。
- `reg-old1.tcl`：强制前 q=1，强制为 0 并跨过 25 ns 时钟沿后再撤销，检查是否恢复旧值。
- `reg.tcl`：在两个时钟沿之间强制和撤销 `q`，并单独观察复位有效时撤销。
- `reg-before.tcl`：在下一个上升沿之前撤销 Tcl 强制，检查当前值和后续采样。
- `tcl-force-unsupported.tcl`：确认这个版本的 Tcl 是否提供 `force`、`release` 命令。
- `run-hdl-compare.tcl`：运行原生 Verilog 对照。
- `run.bat`：依次编译、细化并运行全部场景。
- `results/`：2017.4 上实际运行得到的文本日志。

## 复现

Windows 安装 Vivado 2017.4 后，在本目录打开命令提示符：

```bat
run.bat
```

如果安装位置不是 `D:\Xilinx\Vivado\2017.4`，先设置 `XILINX_VIVADO`：

```bat
set XILINX_VIVADO=C:\Xilinx\Vivado\2017.4
run.bat
```

也可以手工执行：

```bat
xvlog force_demo.v tb_force_demo.v tb_hdl_compare.v
xelab -debug typical tb_force_demo -s ef011_snap
xelab -debug typical tb_hdl_compare -s hdl_compare_snap
xsim ef011_snap -tclbatch baseline.tcl
xsim ef011_snap -tclbatch wire.tcl
xsim ef011_snap -tclbatch wire-release-high.tcl
xsim ef011_snap -tclbatch reg-old1.tcl
xsim ef011_snap -tclbatch reg-before.tcl
xsim ef011_snap -tclbatch reg.tcl
xsim hdl_compare_snap -tclbatch run-hdl-compare.tcl
```

`unsupported.log` 中两条 `invalid command name` 是命令存在性检查的预期输出，
用于区分 Tcl 命令和 Verilog 过程语句，不代表编译或细化失败。

## 本次观察到的边界

- 当前版本的 XSim Tcl 没有 `force`、`release` 命令；Tcl 侧使用 `add_force`
  创建强制对象，保存返回的对象名，再交给 `remove_forces`。
- `w` 被强制为 1 后，driver 在 31 ns 变高、33 ns 变低期间仍保持 1；在 31 ns
  driver=1 时撤销，`w` 仍为 1，到 33 ns driver=0 后才变 0。41 ns 和 43 ns
  的另一组观察也分别跟随 driver 为 1、0，说明撤销不是恢复强制前的旧值。
- `q` 在 20 ns 强制前为 1、被强制为 0 并跨过 25 ns 时钟沿后，30 ns 撤销
  Tcl 强制仍为 0，没有回到强制前的 1。
- 原生 Verilog `release u_after.q` 在 40 ns 执行后，`q` 仍为 1，直到 45 ns
  的有效时钟沿才被 D 更新为 0；复位有效的实例在 57 ns 撤销后仍为 1，到
  65 ns 的复位时钟沿变为 0。
- 同一设计、同一时段的 Tcl `remove_forces` 观察中，`q` 在撤销命令返回时
  立即显示 0；在 33 ns、40 ns 和复位有效时的 57 ns 都观察到这一现象。
  因此不要把原生 Verilog `release` 的保持行为直接套到这个版本的 Tcl 操作上，
  应以撤销后的当前值和下一个有效时钟沿分别验收。

这些数值来自 Vivado Simulator 2017.4（SW Build 2086221），时间精度为 1 ps。
其他模拟器、其他版本或不同过程赋值调度可能有差异，不应把本实验的瞬时值
当成跨工具通用承诺。
