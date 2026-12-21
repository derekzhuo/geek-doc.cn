# XL6009：5V 转 12V 升压接线与开环功率级仿真

**对应教程**：https://geek-doc.cn/chip-design/chip-ref/xl6009.html

## 文件

- `xl6009.kicad_sch`：KiCad 10 原理图，包含输入电容、22µH 电感、SS34 肖特基、两只 22µF 输出电容、8.66kΩ/1kΩ 反馈分压和 24Ω 负载。
- `xl6009.json`：元件与网络清单，便于逐脚核对；打开原理图不需要此文件。
- `xl6009_ripple.cir`：5V 输入、24Ω 负载、固定占空比 0.597 的稳态测量。
- `xl6009_duty_sweep.cir`：24Ω 负载下的占空比扫描，`d=0.50、0.55、0.597、0.65`。
- `xl6009_load_sweep.cir`：固定占空比下的负载扫描，网表列表为 48Ω、24Ω、12Ω。
- `xl6009_cout_sweep.cir`：12Ω 负载下的输出容量对照，`cval=22µF、44µF`。
- `run-kicad.bat`：升级原理图、导出 SVG 并运行 ERC。
- `run-ltspice.bat`：依次运行四组 LTspice 批处理仿真。
- `results/`：本次 KiCad ERC 报告与 LTspice 测量日志。

## 复现

### KiCad 10

用原理图编辑器打开 `xl6009.kicad_sch`，或在 Windows 上运行：

```bat
run-kicad.bat
```

脚本默认 KiCad 安装在 `%LOCALAPPDATA%\Programs\KiCad\10.0`。本次 ERC 为 0 Errors、0 Warnings。

原理图借用 `Connector_Generic:Conn_01x05` 的五脚图形表示 TO263-5L 封装的 XL6009，实例标注为“XL6009 pin numbers”。引脚顺序为 1 GND、2 EN、3 SW、4 VIN、5 FB。借用只限图形，不表示该连接器与芯片电气等同；PCB 设计仍需使用与实际封装和焊盘匹配的符号、封装及引脚映射。

### LTspice 26.1.1

在 Windows 上运行：

```bat
run-ltspice.bat
```

也可在 LTspice 已加入 `PATH` 时分别执行：

```bash
LTspice.exe -b xl6009_ripple.cir
LTspice.exe -b xl6009_duty_sweep.cir
LTspice.exe -b xl6009_load_sweep.cir
LTspice.exe -b xl6009_cout_sweep.cir
```

`.raw` 是仿真中间文件，`.meas` 结果写入同名 `.log`。测量窗口均为 8–11ms，瞬态仿真在 12ms 结束。

LTspice 对 `.step param ... list` 按数值升序执行。负载日志的 step 1、2、3 因此依次是 12Ω、24Ω、48Ω，而不是网表中的列表顺序。

## 模型假设与结果边界

开关频率为 400kHz，主开关使用压控开关宏模型，`Ron=50mΩ`；SS34 使用 `Ron=20mΩ、Vfwd=0.4V` 的近似模型；电感为 22µH、`Rser=20mΩ`。标称功率级使用两只 22µF 输出电容，每只 `Rser=10mΩ`。容量扫描的两组都使用 `Rser=5mΩ`，只比较容量变化，不是“移除一只电容且 ESR 同时翻倍”的完整对照。

标称工作点的日志结果为：平均输出 11.815452V，输出纹波 21.975517mVpp，电感平均电流 1.220479A、最小值 1.053882A、最大值 1.386902A。12Ω 档的输出平均电流为 0.970160A，电感峰值为 2.568580A。44µF 相对 22µF 将该负载下的输出纹波从 76.899529mVpp 降到 44.069290mVpp。

这些电路是固定占空比的开环行为模型，不含 XL6009 的反馈环路、误差补偿、软启动、UVLO、逐周期限流、过温关断和 EN 逻辑。50mΩ 开关导通电阻也是教学模型假设，不是数据手册参数。模型不能用于验证真片闭环稳压、稳定性、限流跳闸、短路保护、热性能或实际效率；ERC 通过也只说明当前原理图在所采用规则下没有报告错误和警告。
