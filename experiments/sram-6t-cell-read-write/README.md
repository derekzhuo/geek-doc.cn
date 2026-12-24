# SRAM 6T 单元读写边界：ngspice-47 读扰动与写翻转扫描

配套文章（主站）：`chip-design/intermediate/14-sram-cell-senseamp.md`（原地扩写版）；公众号同步稿 `sram-6t-cell-read-write`。

## 目的

用 ngspice-47 的 LEVEL=1 教学 MOSFET 模型搭一个 6T SRAM 位单元（2 PMOS 上拉 + 2 NMOS 下拉 + 2 NMOS 访问管），只做两件可复现的事：

1. **读扫描**：存储 0 的单元在预充到 VDD 的位线上读出时，量「存储 0 节点的读扰动电压 `V_Q,max`」和「位线小摆幅 `ΔV_BL`」，扫 cell ratio `CR = (W/L)_driver / (W/L)_access` 找失守边界；
2. **写扫描**：对存储 1 的单元强制写 0（BL 经 200 Ω 写驱动器拉 0、BLB=1.2 V），扫 pull-up ratio `PR = (W/L)_pullup / (W/L)_access` 找写不进去的边界；
3. 用 DC 扫描量反相器翻转阈值 `VM`，作为读扰动是否越界的判据。

## 模型与参数

- 模型：`.model NMOD nmos (LEVEL=1 VTO=0.4 KP=200u LAMBDA=0.05)`、`.model PMOD pmos (LEVEL=1 VTO=-0.4 KP=80u LAMBDA=0.05)`，所有管子 `L = 0.5 µm`，电源 `VDD = 1.2 V`。
- 位线：`Cbl = Cblb = 500 fF`，预充用 `RON=20 Ω` 开关。
- 读时序：0→1 ns 预充（BL/BLB 到 VDD，WL=0），1 ns 撤预充、开 WL 并保持 1 ns，观察 1–2.2 ns 窗口；写时序：0→1 ns WL=0、BL/BLB 由写驱动器拉成目标值，1–3 ns WL=1.2 V 写 2 ns。
- 扫描：
  - 读：`Wd = 2.0 µm`、`Wp = 1.0 µm`，`Wa ∈ {12, 10, 8, 6, 3, 2, 1.333, 1.0, 0.8, 0.5} µm` → `CR = Wd/Wa ∈ {0.17, 0.20, 0.25, 0.33, 0.67, 1.0, 1.5, 2.0, 2.5, 4.0}`。
  - 写：`Wd = 2.0 µm`、`Wa = 1.0 µm`，`Wp ∈ {0.5, 1.0, 1.5, 2.0, 3.0, 4.0, 6.0, 10.0, 15.0, 20.0, 30.0} µm` → `PR = Wp/Wa`。
  - 反相器 `VM`：`Wd = 2.0 µm`，`Wp = 0.5/1/1.5/2/3 µm` 的 DC 扫描。

## 运行

```bash
make results          # = python3 run_experiments.py --out results
make plots            # = python3 make_site_charts.py --out figures（需 matplotlib）
```

依赖：本地 `ngspice`（实测 ngspice-47），Python 3 标准库；`make plots` 另需 matplotlib。

## 结果摘要（见 `results/run1.log`）

- 反相器翻转阈值：`Wp=1.0 µm` 时 `VM = 0.5232 V`（`Wp` 0.5→3.0 µm 为 0.4975→0.5744 V）。
- 读扫描（`Wd=2 µm, Wp=1 µm`，`VM=0.5232 V`）：`CR=4.0` 读扰动 0.0881 V、`ΔV_BL=0.1093 V`；`CR=2.0` 0.1516 V / 0.1809 V；`CR=1.0` 0.2393 V / 0.2697 V；`CR=0.25` 0.4489 V / 0.4219 V（未翻）；`CR=0.20` 与 `0.17` 存储节点被抬过 VM，读出末态落到 `q=qb≈0.5239 V` 的亚稳点（读破坏）。
- 写扫描（`Wd=2 µm, Wa=1 µm`）：`PR=0.5~6.0` 写 0 成功（翻转在 WL 开后 35~50 ps 内完成）；`PR=10~30` 写不进去，末态仍 `q=VDD、qb=0`。

## 模型边界

LEVEL=1 平方律模型无亚阈值、无 DIBL/失配/寄生结电容、内部节点无分布电容、写驱动器是理想 200 Ω 电压源；因此这里的 CR/PR 失守点只说明「一阶模型里电荷对抗的走向」，**不代表具体工艺的设计规则**（真实 SRAM 编译器会按 PDK、统计失配、低 VDD 与可靠性要求把 CR/PR 卡在更保守的窗口）。

## 文件

| 文件 | 说明 |
|---|---|
| `run_experiments.py` | 网表生成、ngspice 运行、波形解析与 `results/*.csv` / `run1.log` 输出 |
| `results/` | `read_sweep.csv`、`write_sweep.csv`、`trip_points.csv`、`read_cr*.csv`、`write_pr*.csv`、`run1.log` |
| `make_site_charts.py` | 从三个汇总 CSV 生成站点 SVG 图（读扫描 `sram-6t-read-disturb.svg`、写扫描 `sram-6t-write-flip.svg`） |
| `Makefile` | `make results` / `make plots` |
