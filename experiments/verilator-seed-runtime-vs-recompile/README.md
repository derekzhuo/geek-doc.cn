# 随机种子回归：运行期传参与逐种子重编译的成本对比（verilator-seed-runtime-vs-recompile）

**对应教程**：<https://geek-doc.cn/eda/flow-verilator-seed-runtime-vs-recompile.html>（上线后生效）

同一个多项式累加 DUT、同一份 xorshift32 激励发生器，对比两条随机回归路线：

- **RUNTIME**：仿真器只构建一次，种子经运行期 plusarg `+SEED=<n>` 传入，同一二进制扫完整个种子集合；
- **RECOMPILE**：种子经编译期参数 `-GSEED=<n>` 烘焙进二进制，每个种子都做一次完整 Verilator 编译，再运行各自的二进制。

两条路线共享同一套 FNV-1a 校验和：同一种子在两种模式下必须得到完全相同的 checksum，不同种子必须得到不同 checksum，以此证明运行期传参确实改变了激励，而不是被常量折叠成同一份输入。

## 目录结构

```text
rtl/poly_acc.sv       多项式累加 DUT（平方、异或、移位后累加）
tb/tb_top.sv          周期级 testbench：xorshift32 激励 + FNV-1a checksum，plusarg/参数双模式
cpp/tb_main.cpp       Verilator C++ 入口，手动翻转时钟直到 done
Makefile              Verilator 5.020，--no-timing 周期级构建，-GSEED 烘焙种子
functional.sh         跨模式等价、种子敏感性、确定性与零种子阴性对照（命令回显）
run.sh                8 个种子各 3 轮：一次构建复用 vs 逐种子重编译的完整扫档
summarize.sh          从 results/latest/measurements.tsv 取中位数与 N 种子成本模型
tools/time-wrap.py    零依赖计时包装器，输出 wall/user/sys 与最大 RSS
results/              功能对照日志、逐次测量 TSV 与原始计时输出
```

## 复现

依赖 Verilator 5.x（实测 5.020）、g++（实测 13.3）与 Python 3（仅计时包装器使用标准库）：

```bash
make build SEED=1                     # 构建一个烘焙了 SEED=1 的仿真器
./functional.sh                       # 秒级功能核对：等价性、敏感性、确定性、非法种子
./run.sh                              # 完整扫档：8 种子 × 3 轮，两种路线
./summarize.sh                        # 中位数、checksum 对账与 N 种子总成本模型
```

## 实测结论（2026-12-06，Verilator 5.020，100 万交易/种子，容器环境）

- 单次完整编译中位数约 3.7 s，单次仿真运行中位数约 0.13 s，编译约为单次运行的 28 倍；
- 8 个种子：RUNTIME 总成本约 4.77 s，RECOMPILE 约 30.52 s，相差约 6.4 倍；
- 8 个种子在两种模式下 checksum 两两相同且彼此不同，运行期传参没有被常量折叠，激励确实随种子改变；
- 两种路线运行期最大 RSS 中位数均为 11264 KB，内存占用没有差别。
