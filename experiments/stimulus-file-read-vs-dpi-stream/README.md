# 激励文件回放与 DPI 按需生成对照实验

**对应教程**：<https://geek-doc.cn/eda/flow-stimulus-file-read-vs-dpi-stream.html>（文章上线后生效）

同一个一级流水 DUT、同一个 SystemVerilog testbench、同一个 `stimulus_next` DPI 取数接口。C++ 后端只有两种：

- `file`：打开预生成文件，每次用 `fread` 读取一条 16 字节记录；不使用 `mmap`，不把文件或完整记录数组载入内存。
- `stream`：按 seed 和序号即时执行同一个确定性生成器；不预生成整份 vector。

两条路径随后共用输入哈希、最多少量在途记录的期望队列、DUT 输出检查和输出哈希。实验测量的是“激励从哪里来”，不是 DPI 调用粒度，也不是 `mmap` 与 `fread` 的读取 API 差异。

## 一键复现

需要 Verilator 5.x、支持 C++17 的 g++、GNU make 和 Python 3。容器内可直接执行：

```bash
docker run --rm -v "$PWD":/work -w /work geek-eda:ccache bash ./run.sh
```

已有相同工具链时：

```bash
./run.sh
```

`run.sh` 会编译仿真器，预生成 3 次文件，每种模式先做 1 次不计入统计的完整预热，再正式测量 5 轮。文件生成后保留在临时目录，全部结束自动删除；测量不包含编译，包含进程启动、DPI 取数、输入哈希、DUT 仿真、输出检查和输出哈希。

只重跑功能、阴性对照并核对已有 CSV 与原始日志：

```bash
./verify.sh
```

本次环境为 Verilator 5.020、g++ 13.3.0、Python 3.12.3。可用 `TXNS`、`ROUNDS`、`PREGEN_ROUNDS`、`SEED` 覆盖默认值；`PREGEN_ROUNDS` 至少为 1，`SEED` 取 0～4294967295。若修改 `SEED` 或 `PREGEN_ROUNDS`，后续 `verify.sh` 也要传入相同值。

```bash
TXNS=1000000 ROUNDS=5 SEED=20261217 ./run.sh
SEED=20261217 ./verify.sh
```

## 记录与对账

每条记录固定 16 字节，四个字段均为小端 `uint32_t`：

| 偏移 | 字段 | 含义 |
|---:|---|---|
| 0 | `id` | 从 0 递增的交易序号 |
| 4 | `data` | xorshift32 生成并送入 DUT 的数据 |
| 8 | `payload_a` | 第二次 xorshift32 状态，参与输入哈希 |
| 12 | `payload_b` | 由 `data`、循环移位和序号混合，参与输入哈希 |

文件没有额外头部，字节数必须严格等于 `TXNS × 16`。seed 是生成参数，不写进文件；文件回放时 `+SEED=` 只作为本次运行标签，不改变文件内容。

输入哈希对全部 16 字节做 FNV-1a 64；输出哈希对期望 `id` 和实际 DUT `data` 拼接的 8 字节做 FNV-1a 64。程序只打印输入哈希，不把它与可信摘要自动比较；接入 CI 时需由外层回归系统核对已知正确值，或把期望摘要传入仿真并强制校验。小规模功能测试另用 Python 独立实现生成器和两个哈希，不只是让 C++ 两条路径互相对拍。

本次 8,388,608 笔交易的共同结果：

```text
input_hash=0dcaedb633a276cf
output_hash=28eecdd95bde6f01
checked=8388608
mismatches=0
status=PASS
```

`verify.py` 还会验证：换 seed 后输入与输出哈希都改变；缺失文件、截断 7 字节、完整文件后多 1 字节和 `TXNS` 少 1 导致的长度不符都必须非零退出，并打印明确的 `STIM_ERROR`。小规模功能测试中，超长文件报告 `actual=160049 expected=160048`。

## 本次实测结果

规模为 8,388,608 笔，文件 134,217,728 字节（128 MiB），seed 文本 9 字节。页缓存处于温热状态，未执行全局 `drop_caches`；每轮由 `fork + exec` 启动新进程，父进程通过 `wait4` 取得该子进程的 user/sys CPU 和最大 RSS。

| 模式 | 墙钟中位数（秒） | 最小～最大（秒） | user 中位数（秒） | sys 中位数（秒） | RSS 中位数（KiB） | 额外磁盘 |
|---|---:|---:|---:|---:|---:|---:|
| 文件回放 | 1.189882 | 1.184423～1.376376 | 1.167688 | 0.025057 | 10188 | 128 MiB |
| 按需生成 | 0.988906 | 0.985724～0.997114 | 0.982425 | 0.004004 | 10188 | 0 |

文件预生成三轮的墙钟中位数为 0.292916 秒。它是一次性准备成本，不能按每轮重复计算；上表的仿真时间也不含预生成。原始逐轮数据在 `results/runs.csv`、`results/generation.csv` 和 `results/raw/`，汇总在 `results/summary.csv`。

这些数字只代表本容器、温热页缓存、overlayfs、简单 xorshift 生成器和一级流水 DUT。网络文件系统、冷缓存、复杂参考模型或昂贵激励生成器可能给出不同排序；不要把本次 16.9% 的墙钟差异外推成普遍结论。

## 目录

- `rtl/stream_pipe.sv`：一级流水 DUT。
- `tb/tb_top.sv`：驱动、输出检查与结束对账。
- `cpp/stimulus.cpp`：文件/流式后端、哈希和输出队列。
- `cpp/generator.hpp`：两条路径共用的确定性生成器。
- `cpp/gen_stim.cpp`：独立预生成器。
- `scripts/benchmark.py`：逐进程资源采集和 CSV 汇总。
- `scripts/verify.py`：独立序列哈希、阴性对照和结果一致性校验。
- `results/`：本次小型 CSV、环境信息、seed 与原始日志。
