# Verilator 保存/恢复长回归共享初始化实验

**对应教程**：https://geek-doc.cn/eda/flow-verilator-save-restore-long-regression.html（上线后生效）

长回归里多个用例共享同一段昂贵初始化时，Verilator 的 `--savable` 保存/恢复机制能不能省时间？快照管得到模型内部状态，管得到 DPI-C 打开的文件句柄、文件偏移和内存变量吗？本实验用一个带内部累积状态、同时通过 DPI-C 持续写外部文件的 testbench，把三条路径放在同一组确定性激励下对照：

- **冷启动（cold）**：从上电复位一路跑满 N=2,000,000 周期，分段记录前 M=1,500,000 周期初始化段与全程墙钟；
- **快照恢复（save/restore）**：先跑 M 周期并用 `VerilatedSave` 序列化模型状态，新进程里 `VerilatedRestore` 反序列化后续跑至 N，对比内部状态、外部文件与各环节耗时；
- **外部状态失败边界**：恢复前把 DPI 外部文件维持原样、截断一半、整体移走，分别复现空句柄崩溃、数据缺口与历史丢失三种现象，并给出回读重建（replay）的正确恢复写法。

被测设计 `acc_model` 内含周期计数器、Galois LFSR 与 FNV-1a 校验和三组持续演化的内部寄存器；DPI-C 层每条有效数据写一条 8 字节定长记录到外部文件，同时在进程内存里维护独立的侧校验和与记录计数——后者正是快照无法覆盖的状态。

## 环境

- Verilator 5.020（Debian 5.020-1，`--savable` 与 `verilated_save.h` 均随包提供）、g++ 13.3.0，容器镜像 `geek-eda:ccache`（Ubuntu 24.04）；
- 宿主侧需要 Docker；画图脚本另需带 matplotlib 的 Python 环境。

## 运行

容器内一把跑完（构建 → 功能对账 → 失败边界 → 五轮基准 → K 任务盈亏扫描）：

```bash
docker run --rm -v "$PWD/../..:/work" \
  -w /work/experiments/verilator-save-restore-long-regression \
  geek-eda:ccache bash run.sh
```

周期规模可用环境变量调整：`N=4000000 M=3000000 ROUNDS=7 bash run.sh`。

## 目录

- `rtl/acc_model.sv`：带计数器/LFSR/校验和并调用 DPI 的被测设计；
- `cpp/dpi_io.cpp`：DPI-C 外部文件层，`DPI_RECOVERY=naive|reopen|replay` 三种恢复策略；
- `cpp/tb_cold.cpp`、`cpp/tb_save.cpp`、`cpp/tb_restore.cpp`：三个独立 testbench；
- `tools/`：功能对账、失败边界、五轮基准、K 任务扫描脚本；
- `results/`：实测日志与 TSV（二进制数据文件与快照不入库，可由脚本重新生成）。

## 关键结论（本次实测）

- 恢复瞬间模型内部状态与快照点逐位一致，replay 模式下外部文件与冷启动逐字节相同；
- 单个任务走保存/恢复反而比冷启动慢（序列化/反序列化与额外进程是净开销），盈亏来自多任务共享一次初始化：K≥2 后快照方案总墙钟低于 K 次冷启动；
- DPI 文件句柄、文件偏移与内存侧校验和不随快照恢复：naive 写法在恢复后首次写入即 SIGSEGV（退出码 139），截断与移走外部文件分别造成数据缺口和历史丢失，只有回读重建才能同时恢复文件与内存状态。
