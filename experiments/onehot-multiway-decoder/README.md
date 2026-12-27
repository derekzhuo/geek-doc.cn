# 独热编码多路译码：全地址枚举、未映射默认分支与多热错误对照实验

配套主站文章：`soc-qemu/components/onehot-multiway-decoder.md`（R044）。

本实验实现一个参数化独热（one-hot）输出多路译码器（`N` 位地址 → `2^N` 位选择线，带使能与映射掩码），用独立的 Python 参考模型生成全地址枚举向量，并用 iverilog 对拍；同时给出 `onehot0` 检查器、固定优先级编码器与「非互斥优先级链」缺陷对照，量化多热错误的两种后果（被检查器抓住、被下游优先级编码器静默吞掉）以及译码与编码的 Yosys 单元数差异。

## 文件清单

| 路径 | 说明 |
|---|---|
| `rtl/onehot_decoder.v` | 主实现：参数 `N`（默认 3）、`MAPPED` 掩码、`CHECK_EN`；`en=0` 全 0，`en=1` 已映射独热输出，未映射走默认分支全 0 并置 `miss`；`hit`/`miss`/`onehot0` 输出 |
| `rtl/onehot0_check.v` | `onehot0` 检查器：`vec & (vec - 1) == 0` 判定「全 0 或恰好一位为 1」，`onehot0=0` 即多热 |
| `rtl/priority_encoder.v` | 固定优先级（低索引优先）编码器：`2^N` 位请求 → `N` 位 `idx` + 独热 `grant` + `valid` |
| `rtl/priority_chain_nonmutex.v` | 缺陷对照：非互斥优先级链（`addr >= k` 逐级点灯，没有互斥屏蔽），`addr>=1` 即多热 |
| `tb/tb_onehot_multiway_decoder.v` | 自校验 TB：48 条向量对拍 3→8 / 4→16 两个实例 + `onehot0_check` 8 位全空间 256 模式穷举 + `priority_encoder` 8 位请求 256 模式穷举 + 缺陷对照 8 地址 |
| `scripts/gen_vectors.py` | 独立 Python 参考模型与向量生成（查表 + 位运算，不复用 RTL 写法） |
| `vectors/onehot_decoder_vectors.txt` | 生成的 48 条向量（3→8 共 16 组、4→16 共 32 组） |
| `results/run1.log` | 固定工具版本下的完整真实命令输出（`bash run.sh`） |

## 复跑

```bash
cd experiments/onehot-multiway-decoder
bash run.sh
```

依赖：Icarus Verilog 13.0（`iverilog -g2005 -Wall`）、Verilator 5.054、Yosys 0.47、Python 3.15.2。

## 实测结果（本机 macOS x86_64，2026-12-28）

- **向量对拍**：`RESULT=PASS checks=577 fails=0 vec_n3=16 vec_n4=32 disabled=24 mapped=18 unmapped=6 multi_hot_addrs=7 silent_wrong_index=7`
  - 3→8：`MAPPED=8'b1011_0111`，地址 3、6 未映射（6 条已映射、2 条未映射、8 条 en=0）；
  - 4→16：`MAPPED=16'hF0FF`，地址 8..11 未映射（12 条已映射、4 条未映射、16 条 en=0）；
  - 24 条 en=0 向量输出全 0，`disabled_zero=24`；48 条向量 `onehot0_ok=48`（未映射地址全 0 合法）。
- **`onehot0_check` 穷举**：256 个 8 位模式中 `onehot0=9`（全 0 + 8 个独热）、`multi_hot=247`，与 TB 独立数 1 的期望全一致。
- **`priority_encoder` 穷举**：256 个 8 位请求中 `valid=255 invalid=1`，`grant` 恒为 0 或恰好一位。
- **非互斥优先级链对照**：8 个地址中 `multi_hot_addrs=7`、`max_popcount=8`（addr=7 时 `sel=ff`），`onehot0_check` 全部抓住（`flagged_multi_hot=7`）；把多热结果送进低索引优先编码器，7 个地址的索引静默错成 0（`silent_wrong_index=7`）。
- **Verilator 5.054 lint**：`onehot_decoder`（N=3 默认）、`priority_encoder`、`priority_chain_nonmutex` 三个顶层 `--lint-only -Wall -Wno-fatal` 全部零告警，`VERILATOR_LINT=PASS`。
- **Yosys 0.47 单元数**（`proc; opt; stat` 通用单元 / `synth` 通用门级）：

  | 模块 | 通用单元 | synth 门级 |
  |---|---|---:|
  | `onehot_decoder` N=3（含 onehot0 检查） | 8 | 53 |
  | `onehot_decoder` N=3（`CHECK_EN=0`，仅译码主体） | 5 | 25 |
  | `onehot0_check` W=8（单独） | 3 | 28 |
  | `onehot_decoder` N=4（含 onehot0 检查） | 8 | 119 |
  | `priority_encoder` N=3 | 24 | 56 |
  | `priority_chain_nonmutex` N=3 | 24 | 25 |

  说明：这些是 Yosys 内建通用单元/通用门级映射的数量，不是某个工艺库下的面积或时序签核；本实验未估算最高频率。

本机为 macOS + 开源仿真/综合工具，不模拟晶体管级延迟与工艺面积，不代表硅后实测或签核结论。
