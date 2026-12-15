# Verilator 模型内存占用缩放实验

**对应教程**：https://geek-doc.cn/concepts/memory/verilator-model-rss-scaling.html （上线后生效）

这个实验用同一套参数化 RTL 测量 1、16、64、256、1024 个 lane 在 Verilator 生成、C++ 编译/链接和仿真运行阶段的峰值 RSS。每个 lane 有独立 ID、有效输入和系数，所有 `acc`/`tag` 都进入顶层哈希；测试驱动每个周期只提供一个标量输入，并把顶层哈希折叠成最终签名。

## 环境与依赖

原始结果在 Linux 容器中采集，版本如下：

- Ubuntu 24.04 / Linux x86_64 容器
- Verilator 5.020（Debian 5.020-1）
- g++ 13.3.0
- Python 3.12.3
- GNU make 4.3

直接在 Linux 复现时，需要 `verilator_bin`（或 `verilator`）、`g++`、`make`、`python3` 和 `/proc`。macOS 请在 Linux 容器里运行；macOS 的 `ru_maxrss` 单位和 `/proc` 行为不同，不能直接使用本脚本的 KiB 口径。

Ubuntu 24.04 可安装基础依赖：

```bash
sudo apt-get update
sudo apt-get install -y verilator g++ make python3
```

## 一键复现

在本目录执行：

```bash
bash scripts/reproduce.sh
```

默认写入 `results/reproduced-<UTC 时间戳>/`，不会覆盖 `results/raw/`。也可以指定一个尚不存在或为空的目录：

```bash
bash scripts/reproduce.sh results/my-run-01
```

使用 Docker 时，在本目录执行：

```bash
docker run --rm --cpus=4 \
  -v "$PWD:/work" -w /work ubuntu:24.04 \
  bash -lc 'apt-get update && DEBIAN_FRONTEND=noninteractive apt-get install -y verilator g++ make python3 && bash scripts/reproduce.sh results/docker-run-01'
```

`--cpus=4` 只固定本次容器的 CPU 配额；RSS 数值仍会随 Verilator、编译器、标准库和内核版本变化。跨版本比较时请保留 `results/*/environment.txt`，不要把不同版本的绝对值直接拼成一条曲线。

只校验随包原始记录：

```bash
python3 scripts/verify.py --results results/raw
# 或
make verify
```

## 测量口径

- `gen_peak_kb`：直接执行 `verilator_bin` 后由 `wait4` 得到的 `ru_maxrss`。
- `compile_peak_kb`：通过 `COMPILER_PATH` 包装真实的 `cc1plus` 和 `as`，取各编译子进程 `ru_maxrss` 的最大值；不是 `make` 或 `g++` 父进程的 RSS。
- `link_peak_kb`：取 `collect2` 和 `ld` 子进程峰值的最大值。
- `runtime_peak_kb`：先执行一个低 RSS 的小型 C 启动器，再由它 `fork/exec` 仿真程序并 `wait4` 直接子进程，避免把长期运行的 Python 主控进程基线带入低 RSS 仿真；程序内部另用 `getrusage(RUSAGE_SELF)` 记录 `self_peak_kb` 交叉核对。`runtime_wall_s` 由启动器从 `fork` 前计时到 `wait4` 结束，包含目标程序启动和退出等待，不是纯 `eval()` 时间。
- 构建固定 `make -j1`，并设置 `CCACHE_DISABLE=1`。Verilator 使用 `-O2`（控制 Verilator 自身优化），生成 Makefile 的 C++ `OPT_FAST` 在原始构建日志中展开为 `-Os`，两者不是同一个优化开关。
- `ar` 归档和 `make` 父进程没有单独计入编译或链接峰值；这里的数字不是完整构建树的 cgroup 峰值。
- `rss_before_kb`、`rss_after_ctor_kb`、`rss_final_kb` 是读取 `/proc/self/status` 得到的瞬时值，不是峰值，不能替代 `runtime_peak_kb`。
- `root_bytes` 是 `sizeof(Vrss_top___024root)`，只表示根 C++ 对象的大小，不等于整个进程的堆分配，也不等于进程 RSS。
- 主实验固定 100,000 个周期、输入公式和复位序列；每个规模 3 轮。N=16 另有一轮 `--input-add 1` 对照，把每拍 `sample` 在 32 位回绕规则下额外加 1，签名必须改变。
- 本实验不启用波形，也不读取激励文件。因此没有单独测量 VCD/FST 缓冲区或大规模激励预载；运行期 RSS 是可执行文件、运行库、模型和标量测试驱动共同构成的整个进程峰值。

## 结果文件

```text
results/raw/
  manifest.json              规模、轮数、周期和编译选项
  environment.txt            工具版本、CPU/内存配额与采集口径
  runs.csv                   每规模每轮的原始值、签名和结构指标
  summary.csv                各规模三轮中位数
  compiler-processes.csv     每次 cc1plus/as/collect2/ld 的逐进程记录
  input-control.csv          N=16 输入变化对照
  verify.log                 随包结果的一次完整校验输出
  logs/Nxxx/                 生成、构建、运行日志与生成状态字段摘录
```

`lane_indices` 是生成的根头文件中出现的不同 lane 索引数；`state0_mentions` 和 `state1_mentions` 统计原状态字段、`__Vdly__` 延迟更新字段及生成函数引用，因此不必等于 N。本次只有 `acc` 和 `tag` 是 unpacked 数组，不能把这些提及数解释成数组长度。校验脚本还会检查矩阵完整性、重复/缺失轮次、同规模签名一致性、输入变化、编译探针、启动器峰值、程序内峰值与汇总中位数。

`--lanes` 是运行时标签，也会与生成时通过 `-DMODEL_LANES=N` 写入的编译期值交叉校验；手工运行时仍应让它与 Verilator 的 `-GN_LANES` 一致，传错会直接退出。

## 单独运行一个规模

```bash
python3 scripts/run_experiment.py \
  --sizes 16 \
  --rounds 1 \
  --cycles 100000 \
  --out results/single-n16

python3 scripts/verify.py --results results/single-n16
```

`verify.py` 的完整输入对照检查只在矩阵包含 N=16 时执行。所有结果目录都应使用新路径；脚本拒绝写入非空目录。
