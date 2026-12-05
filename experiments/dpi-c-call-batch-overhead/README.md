# DPI-C 逐笔调用与批量调用的边界开销（dpi-c-call-batch-overhead）

**对应教程**：<https://geek-doc.cn/concepts/cpp-perf/dpi-c-call-batch-overhead.html>（上线后生效）

同一个一级流水 DUT、同一份 xorshift32 激励，对比两种 SystemVerilog 到 C++ 的 DPI-C 调用粒度：

- **PER**：每笔交易一次标量 DPI 调用，2000 万笔交易对应 2000 万次跨语言边界；
- **BATCH**：交易先攒进定长数组，按块大小一次性走开放数组（open array）DPI 调用；
- **NONE**：完全不跨 DPI 边界，只保留仿真循环本身，作为耗时地板对照。

三种模式共享同一套 FNV-1a 校验和与逐笔比对逻辑，功能等价性用 checksum、mismatches 与首错 ID 对账。

## 目录结构

```text
rtl/stream_delay.sv   一级流水 DUT
tb/tb_top.sv          周期级 testbench（单时钟 always FSM，plusarg 切模式/块大小/注错）
cpp/refmodel.cpp      DPI-C 参考模型：标量接口与批量接口共享检查逻辑
cpp/tb_main.cpp       Verilator C++ 入口，手动翻转时钟
Makefile              Verilator 5.020，--no-timing 周期级构建
functional.sh         功能等价、尾包/越界边界与注错阴性对照（命令回显）
run.sh                固定 20000003 笔交易、五轮重复的块大小扫档
summarize.sh          从 results/latest/summary.tsv 取五轮中位数
results/              功能对照日志与扫档原始数据
```

## 复现

依赖 Verilator 5.x（实测 5.020）与 g++（实测 13.3）：

```bash
make                                  # 构建周期级仿真器
./run.sh                              # 完整扫档：NONE/PER + 10 个块大小，各 5 轮
./summarize.sh                        # 输出中位数与相对 PER 的加速比
```

快速功能验证（秒级），一条脚本跑完等价性、尾包边界与注错对照：

```bash
./functional.sh
```

也可以逐条手动复现：

```bash
./obj/sim/dpi_batch +MODE=PER +TXNS=100003
./obj/sim/dpi_batch +MODE=BATCH +BLOCK=256 +TXNS=100003
./obj/sim/dpi_batch +MODE=BATCH +BLOCK=7 +TXNS=100003
./obj/sim/dpi_batch +MODE=BATCH +BLOCK=256 +TXNS=100003 +INJECT=12345
```

## 实测结论（20000003 笔交易，五轮中位数，Ubuntu 24.04 容器）

| 模式 | 块大小 | DPI 调用次数 | wall 中位数 (s) | 相对 PER |
|---|---:|---:|---:|---:|
| NONE | — | 0 | 3.18 | 1.22x |
| PER | — | 20000003 | 3.89 | 1.00x |
| BATCH | 1 | 20000003 | 4.19 | 0.93x |
| BATCH | 16 | 1250001 | 3.69 | 1.05x |
| BATCH | 256 | 78126 | 3.66 | 1.06x |
| BATCH | 4096 | 4883 | 3.63 | 1.07x |
| BATCH | 65536 | 306 | 3.65 | 1.07x |

三个关键观察：

1. 块大小为 1 时批量接口反而更慢——开放数组的逐次调用代价比标量 DPI 高，攒批必须真的攒起来才有收益；
2. 收益在块大小 256～4096 触顶，之后调用次数再降也换不到时间，仿真循环本身（NONE 地板 3.18s）才是主项；
3. 最大 RSS 始终在 4.4～4.6MB 区间，两种缓冲策略没有可测的内存差异，选择块大小主要看延迟语义而不是内存。
