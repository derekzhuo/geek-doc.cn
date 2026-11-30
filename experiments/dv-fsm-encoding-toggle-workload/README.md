# FSM 状态编码的加权翻转统计

**对应教程**：https://geek-doc.cn/chip-design/verification/dv-fsm-encoding-toggle-workload.html （上线后生效）

这个实验用 Verilator 对二进制、格雷和独热三种状态编码运行同一条 40 次确定性加权轨迹。C++ 驱动器保存每次转移的源码字、目的码字和 Hamming 距离；独立 Python 校验器从自己的状态表与访问次数重放全部记录，生成汇总 CSV，并精确检查两类负例。

统计对象只有状态寄存器相邻值之间的位变化，不包含时钟、输入、组合逻辑、毛刺或电容。结果不是实际功耗，也不能外推为某个工艺的节能比例。

## 复现

需要 Verilator、GNU Make、Bash 和 Python 3。进入本目录运行：

```bash
make run
```

脚本依次构建并运行 `binary`、`gray`、`onehot` 和功能仍正确但格雷 `WRITE` 码字被改错的 `gray_fault`。正常校验必须返回 0；错误编码校验与篡改统计校验都必须返回 1，外层逐项检查原始退出码，任意其他退出状态都会使回归失败。

主要结果位于：

- `results/binary.csv`、`gray.csv`、`onehot.csv`：三种正常编码的 40 行原始转移记录。
- `results/gray_fault.csv`：错误编码的原始记录。
- `results/summary.csv`：独立校验器重放后生成的汇总。
- `results/check_*.log`、`build_*.log`、`SIM_EXIT`/`CHECK_EXIT` 控制台行：诊断与退出码。
- `results/gray_stats_fault.csv`、`summary_stats_fault.csv`：故意把首行 Hamming 距离从 1 改为 0、把格雷合计从 54 改为 53 的统计负例。

本次正常结果为二进制 72、格雷 54、独热 80；错误格雷编码合计为 62，精确影响 3 类共 14 次转移。统计负例精确产生一项逐行错误和一项汇总错误。

## 重新绘图

matplotlib 必须在虚拟环境中安装和运行。输出路径由调用者指定，脚本只读取 CSV，不预置柱高：

```bash
python3 -m venv /tmp/dv-fsm-toggle-venv
/tmp/dv-fsm-toggle-venv/bin/pip install matplotlib
make plot PYTHON=/tmp/dv-fsm-toggle-venv/bin/python OUT=/tmp/dv-fsm-toggle-workload.svg
```

中文字体优先使用 PingFang SC，主色为 `#2C7BE5`。上图读取 `summary.csv`，下图按原始 CSV 聚合八类转移的加权 Hamming 距离。
