# FST 与 VCD 波形实测：同一份 RTL 的运行耗时、内存与落盘体积对照

**对应教程**：<https://geek-doc.cn/tools/disk/fst-vcd-trace-runtime-storage.html>

用同一个四通道流处理核（`stream_core`：4 个独立 Galois LFSR + 两级流水 + valid/ready 反压）和同一份 C++ 测试平台，固定 20 万周期、87 个信号、每个时钟边沿 dump 一次，只切换 Verilator 的波形后端，对照三种构建：

- **notrace**：不实例化任何 trace 对象，无波形基线；
- **vcd**：`--trace -DTRACE_VCD`，`VerilatedVcdC` 文本波形；
- **fst**：`--trace-fst -DTRACE_FST`，`VerilatedFstC` 块压缩二进制波形。

测量五件事：三形态各五轮的墙钟时间与峰值驻留内存（`/usr/bin/time -v`，报告中位数）、最终波形字节体积、三形态仿真签名一致性、FST↔VCD 互转后的信号数/时间步/关键信号跳变计数，以及互转工具自身的耗时与内存。

## 依赖

- Verilator 5.x（实测 5.020）、g++（支持 C++17，实测 13.3）、GNU make、`/usr/bin/time`
- GTKWave 工具集的 `fst2vcd` / `vcd2fst`（Debian/Ubuntu 的 `gtkwave` 包）
- 复现命令基于 Docker 镜像 `geek-eda:ccache`（Ubuntu 24.04），本机直接装上述工具亦可

## 复现

```bash
make all          # 一次构建 notrace/vcd/fst 三种形态
bash run.sh       # 干净重建 + 五轮计时 + 体积/签名/互转校验，产物落 results/
```

单独复跑某一形态：

```bash
./sim-vcd --cycles 200000 --trace waves/tb.vcd
./sim-fst --cycles 200000 --trace waves/tb.fst
./sim-notrace --cycles 200000
```

`results/` 已附带 2026-12-05 在 Verilator 5.020 / g++ 13.3 / 12 核容器下的实测日志，可与本地输出直接比对。`obj/`、`waves/` 与三个可执行文件由 `.gitignore` 排除，`make clean` 可完全清理。

## 实测结论（results/，20 万周期、五轮中位）

| 指标 | 无波形 | VCD | FST |
|---|---:|---:|---:|
| 墙钟时间（秒） | 0.02 | 0.99 | 1.00 |
| 峰值驻留内存（KiB） | 4324 | 4468 | 133760 |
| 波形体积（字节） | — | 116181939（约 110.8 MiB） | 2045569（约 1.95 MiB） |
| 仿真签名 | `0x1d2ef7e42` | `0x1d2ef7e42` | `0x1d2ef7e42` |

互转校验：FST 回转 VCD 与原生 VCD 均为 87 个 `$var`、400008 个时间步；通道 0 的 LFSR 信号跳变均为 200002 次（短 ID 不同属正常，层次名与跳变序列一致）。`fst2vcd` 三轮约 1.11–1.16 秒、峰值约 25 MiB；`vcd2fst` 三轮约 1.40–1.43 秒、峰值约 131 MiB。

体积比 56.8 倍对应本设计的信号位宽、翻转率与运行时长，不应外推到不同压缩配置；容器内无 `drop_caches` 权限，互转耗时为暖缓存下的处理成本。
