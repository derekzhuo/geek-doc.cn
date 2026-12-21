# HT7333：3.3V 低功耗 LDO 接线、输入电流与压差实验

**对应教程**：https://geek-doc.cn/chip-design/chip-ref/ht7333.html

## 内容

- `kicad/ht7333.kicad_sch`：KiCad 10 原理图，包含 2S 锂离子电池输入、10µF 输入电容、10µF 输出电容、100nF 旁路和 1kΩ 静态负载。
- `kicad/circuits/ht7333.json`：元件、脚号与网络清单；重新生成原理图时使用。
- `kicad/generate.mjs`：从当前 KiCad 符号库提取图形并生成原理图的 Node.js 脚本。
- `ltspice/ht7333_iq_sweep.cir`：`VIN=4.3V`，负载从 0 扫描到 50mA，在 0、10µA、100µA、1mA、10mA、40mA 处测量输入电流与输出电压。
- `ltspice/ht7333_iq_voltage.cir`：固定空载模型，在 4.3、8、12V 输入处测量输入电流。
- `ltspice/ht7333_dropout_sweep.cir`：依次设置 1、10、40、80mA 负载，扫描输入电压并测量输出降到 3.234V 时的压差。
- `results/`：本次 KiCad ERC 报告与 LTspice 原始测量日志。公开 LTspice 日志增加了命令与工具链头，替换运行目录和时间并统一换行，测量数值未改。
- `run-kicad.bat`、`run-ltspice.bat`：Windows 复现脚本。

## 复现 KiCad ERC

需要 Node.js 18+ 和 KiCad 10。直接用原理图编辑器打开 `kicad/ht7333.kicad_sch` 也可以查看；在 Windows 上运行：

```bat
run-kicad.bat
```

脚本默认 KiCad 安装在 `%LOCALAPPDATA%\Programs\KiCad\10.0`，也可通过 `KICAD_BIN` 和 `KICAD_SYMBOL_DIR` 覆盖。ERC 输出到 `results/kicad-erc.rpt`，本次结果为 0 Errors、0 Warnings。

原理图借用 `Regulator_Linear:MCP1703Ax-330xxMB` 的三脚稳压器图形，实例值明确写为 `HT7333-A SOT-89`。借用只限图形，不表示两个型号的封装、电气特性或厂商相同。HT7333-A 在本篇 SOT-89 封装下的脚号为 1 GND、2 VIN、3 VOUT；设计 PCB 时必须重新核对实际符号、封装、焊盘和 1 脚方向。

J1 的 `BATTERY 2S LI-ION` 表示两串锂离子电池，满电约 8.4V。不要据此把它改成满电 12.6V 的 3S 锂电；其他输入电源还需核对最高电压、浪涌和热损耗。ERC 通过只代表当前规则集下没有报告连接错误和警告，不代表封装、极性、耐压、温升或实物功能已经验证。

## 复现 LTspice

需要 LTspice 26.1.1 或兼容的 LTspice 版本。在 Windows 上运行：

```bat
run-ltspice.bat
```

也可在 `ltspice/` 目录分别执行：

```bat
LTspice.exe -b ht7333_iq_sweep.cir
LTspice.exe -b ht7333_iq_voltage.cir
LTspice.exe -b ht7333_dropout_sweep.cir
```

脚本默认程序位于 `%LOCALAPPDATA%\Programs\ADI\LTspice\LTspice.exe`，可用 `LTSPICE_EXE` 覆盖。`.meas` 结果写在同名 `.log` 中，`.raw` 是仿真中间文件。

本次负载扫描得到：空载输入电流约 3.50000005µA，10µA 负载时约 13.5000000µA，100µA 时约 103.500002µA，1mA 时约 1.00349996mA，10mA 时约 10.0034997mA，40mA 时约 40.0035009mA。4.3、8、12V 三个输入点在固定 Iq 模型中都约为 3.50000005µA。

压差扫描得到：1mA 时约 31.500mV，10mA 时约 45.000mV，40mA 时约 90.000mV，80mA 时约 150.000mV。这里的判据是输出降到 3.234V，即 3.3V 目标值的 98%。

## 模型边界

这些网表是显式的教学行为模型，不是 Holtek 提供或认证的 SPICE 模型。`I1` 把静态电流固定为 3.5µA，不模拟它随输入电压、温度、批次、负载和启动过程的变化。`RREG=0.57Ω` 用于贴近手册中 1mA 至 80mA 约 45mV 的典型负载调整率；`VDO0=30mV`、`RDO=1.5Ω` 是为构造压差趋势选取的教学参数。只有 40mA、90mV 压差和 3.5µA 空载典型值等锚点来自 HT73xx Rev.1.80，其余点不是厂商曲线。

模型不含误差放大器动态、启动、负载瞬态、限流、短路、过温、噪声、电源抑制、电容 ESR 和 PCB 寄生参数，也不进行电热耦合。不能用它验证真片稳定性、最差批次、保护动作、实际续航或温升。数据手册中的 250mA、500mW 和 150°C 最大结温各有测试条件和额定边界；实际设计还需核对最高输入、最大负载、铜皮与散热、环境温度和电池截止电压。
