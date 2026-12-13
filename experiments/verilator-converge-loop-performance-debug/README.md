# Verilator 组合收敛环的性能取证实验

**对应教程**：https://geek-doc.cn/eda/flow-verilator-converge-loop-performance-debug.html（上线后生效）

长仿真突然变慢时，怎样证明瓶颈是 Verilator 对组合环做的收敛迭代，而不是普通的组合逻辑热点？本实验用同一组节点构造三种功能可对账的模型，把结构证据、运行时趟数与墙钟数据串成一条取证链：

- **`ring_loop`（组合环）**：N 个节点首尾相连的优先级选择环，`g[i] = req[i] ? pri[i] : g[i-1]`，无寄存器，Verilator 报 `UNOPTFLAT` 并生成迭代求值区；
- **`ring_flat`（无环重写）**：同一优先级函数的反向扫描实现，纯组合、无环，可被正常调度展平；
- **`ring_cut`（打拍拆环）**：反馈路径全部经过一级寄存器，环被彻底切断，附 C++ 金模型逐拍自检；
- **`osc`（不收敛反例）**：`assign x = en ? ~x : seed` 的振荡环，有环但不存在不动点，运行时必然撞收敛上限。

三种正常模型跑同一条确定性 xorshift32 激励，用 FNV-1a 指纹、前 64 拍边沿 TSV 与窗口末值逐拍对账；`osc` 作为「真实不收敛」的定性反例。

## 环境

- Verilator 5.020（Debian 5.020-1）、g++ 13.3.0，容器镜像 `geek-eda:ccache`（Ubuntu 24.04）；
- 宿主侧需要 Node.js（校验与汇总脚本）、Docker；
- 峰值 RSS 由 harness 读取 `/proc/self/status` 的 `VmHWM`，gprof 剖析依赖 Linux 工具链，仿真进程需在 Linux 容器内运行。

## 运行

容器内一把跑完（静态证据 → 构建 → 功能对账 → 不收敛实证 → gprof → 基准 → 环深扫描）：

```bash
docker run --rm -v "$PWD/../..:/work" \
  -w /work/experiments/verilator-converge-loop-performance-debug \
  geek-eda:ccache bash run.sh
```

宿主侧入口（脚本自动按仓库实际位置挂载，容器内执行、宿主侧做 node 校验与汇总）：

```bash
bash tools/docker-functional.sh   # 功能等价 + 阴性对照 + 确定性复跑 + 九项 node 对账
bash tools/docker-bench.sh        # 每模式 5 轮独立进程基准 + 中位数/区间汇总
```

原生 Linux 已装 Verilator 5.x、g++、gprof 与 Node.js 时也可直接：

```bash
make all
bash run.sh
node tools/validate.mjs
node tools/summarize.mjs
```

可调变量：`N`（环节点数，默认 16，make 参数）、`CYCLES`（每进程仿真拍数，功能段默认 200000、基准段 1000000）、`ROUNDS`（基准轮数，默认 5），均通过 make 参数或环境变量覆盖。

## 判据

`tools/validate.mjs` 共 9 条检查，任一不过即退出非零：

1. 环模型与无环重写的前 64 拍输出逐条一致；
2. 全周期 FNV-1a 指纹一致（同一组合函数、同一不动点）；
3. 全部保持窗窗口末值一致；
4. 打拍模型跳过预热窗后与环模型窗口末值一致（12499 个保持窗）；
5. 激励扰动阴性对照被指纹抓到（正常 `4677da75` 对扰动 `9c55ff15`）；
6. 同一扰动反映到逐拍边沿输出；
7. 独立复跑与首次结果逐字节一致（确定性）；
8. 打拍模型每拍输出匹配 C++ 金模型，零失配；
9. 振荡环运行时撞 100 趟收敛上限中止（exit 134 且报 `Input combinational region did not converge`）。

## 取证链与参考结果（2026-12 实测，N=16）

1. **结构证据**：`ring_loop` 触发 `UNOPTFLAT` 并给出 Example path；`--stats` 中其调度类为 `hybrid 225 / combinational 0`，无环重写为 `combinational 719 / hybrid 0`，打拍版为 `clocked 10 / combinational 225 / hybrid 0`。`-Wno-UNOPTFLAT` 只压告警，豁免后 stats 签名仍是 `hybrid 225`。
2. **生成代码证据**：环模型生成 `while (__VicoContinue)` 迭代区、`0x64U < __VicoIterCount` 的 100 趟硬上限与不收敛 fatal 文案；注意无环模型同样带有这套通用 ico 迭代外壳与 fatal 字符串（实测两者 fatal 站点均为 2、while 均为 1），所以生成代码里有没有 fatal 字符串不能作为有环判据，真正的区分点是 `--stats` 的 hybrid 调度类与 gprof 运行时趟数。
3. **趟数证据（gprof 精确计数）**：同一模型两种激励，每个 eval 的 `ico_comb` 调用次数——混合保持激励 1.507 次、每拍旋转单请求 8.969 次；无环重写两种激励均为 0。跨环深扫描呈线性：N=4/8/16/32 对应 2.875/5.500/8.969/17.499 次/eval，约为 N/2+1，即平均传播距离。
4. **不收敛反例**：振荡环不存在不动点，100 趟后 fatal 中止；可收敛环在有限趟内 settle 并与无环模型指纹一致，二者有本质区别。
5. **功能与工作量**：5 轮 × 100 万拍独立进程基准（`worst` 保持激励），环模型墙钟中位数 132.6 ms（132.6 ns/拍），无环重写 242.1 ms（242.1 ns/拍），打拍版 271.4 ms（271.4 ns/拍，每拍两次 eval、金模型零失配）；三者峰值 RSS 均约 4 MB。墙钟二进制与 `--prof-c` 插桩构建完全分离，gprof 探针不进入基准数据。

## 边界与诚实声明

- 本实验不支持「组合环一定更慢」的笼统结论。这里的无环重写是 O(N²) 反向扫描，N=16 时门数工作量本身大于环上的平均收敛趟数，墙钟反而更慢（中位数比值 0.55 倍）；环深扫描中 N=32 时无环版才明显劣化（held 激励 324.9 ns/拍 对 121.9 ns/拍，0.38 倍）。小模型墙钟还受 testbench 固定开销主导，ns/拍随 N 的变化不能当作环开销的直接证据，收敛趟数应以 gprof 计数为准；环深墙钟扫描每点为单次运行，不设重复轮次。
- 组合环的真实代价是三项：迭代求值的趟数随激励与环深变化、调度器无法展平合并（`Combined CFuncs` 为 2 对无环版 0）、以及不存在不动点时直接 fatal。是否改写要结合门数、时序与可收敛性一起判断。
- 打拍拆环引入一个保持窗的传播延迟，对账必须跳过预热窗；它不是零成本等价替换，会改变流水线时序语义。

## 结果文件（`results/`）

- `static/`：三模型 lint 日志、`--stats` 摘要、豁免对照、生成代码迭代区摘录；
- `func_*.{edge,window,checksum}.tsv` 与 `functional.log`：功能对账原始数据与运行日志；
- `osc-runtime.log`：振荡环不收敛中止记录；
- `prof/pass-count.tsv`、`prof/pass-count-sweep.tsv`：gprof 收敛趟数计数与环深扫描；
- `bench.tsv`、`summary.txt`：5 轮基准明细与中位数/区间汇总；
- `sweep-held.tsv`、`sweep-cycle.tsv`：两种激励下 N=4/8/16/32 的每拍墙钟。

## 目录约定

`obj_dir/` 为构建产物、`gmon.out` 为 gprof 采样文件，均已在 `.gitignore` 忽略；基准与扫描的逐轮回放 TSV 由脚本在汇总后自动清理，只保留日志与汇总表。`make clean` 只删除构建目录，不清理已归档 results。仓库只保留源码、脚本、README 与归档 results。
