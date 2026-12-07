# flow-yosys-fsm-recode-encoding-matrix

**对应教程**：https://geek-doc.cn/eda/flow-yosys-fsm-recode-encoding-matrix.html

用 Yosys 0.33 的 `fsm_detect / fsm_extract / fsm_recode / fsm_expand` 系列 pass 研究同一只六状态 Moore FSM 在不同状态编码下的识别、重编码与综合资源差异。所有实验在 Docker 镜像 `geek-eda:0.4-flow`（Yosys 0.33 + Icarus Verilog 12.0）内运行。

## 设计文件

| 文件 | 写法 |
|---|---|
| `fsm_moore.v` | 教科书两段式 Moore FSM，状态向量不带 `fsm_encoding` 属性（auto） |
| `fsm_moore_attr_binary.v` | 行为相同，状态寄存器显式 `(* fsm_encoding="binary" *)` |
| `fsm_moore_attr_onehot.v` | 行为相同，状态寄存器显式 `(* fsm_encoding="one-hot" *)` |
| `fsm_manual_onehot.v` | 六个独立 1 位寄存器手工拼 one-hot，无编码状态向量、无 `case(state)`，作为 FSM 识别边界 |
| `ref_wrap.v` / `tb_fsm.v` | 把 RTL 包成 `ref_dut`，与门级 `gate_dut` 在同一 LFSR 激励下逐拍比对 `mode` |
| `tb_manual.v` | 教科书 FSM 与手工 one-hot 版本的行为对照 |

## 实测结论

### 识别与重编码（run-flow.sh）

- 标准两段式写法被 `fsm_detect` 命中（`Found FSM state register`），`fsm_extract` 提取出 6 个状态码，生成一个 `$fsm` 单元格。
- 漏掉 `proc` 时 `fsm_detect/fsm_extract` 不报错、只静默空转（无 `Found/Extracting FSM`）；`Ignoring module ... contains processes` 告警其实由 `opt` 发出，见 `run-noproc.sh` 对照。
- `fsm_recode -encoding binary`：原状态码本就是紧凑二进制，日志打印 `existing encoding is already a packed binary encoding`，encfile 为空（恒等重编码），`$fsm.STATE_BITS=3`。
- `fsm_recode -encoding one-hot`：令牌必须写连字符 `one-hot`（写成 `onehot` 直接报 `FSM encoding 'onehot' is not supported`）；encfile 给出 6 位独热映射（`000→-----1` 等），`STATE_BITS=6`。
- 显式 `fsm_encoding="one-hot"` 属性优先于命令行：即使命令请求 `-encoding binary`，recode 仍按 one-hot 出映射，`STATE_BITS=6`。
- 手工 one-hot 不被识别：`fsm_detect/fsm_extract` 执行但零 `Found/Extracting FSM`，只生成 6 个独立 DFF。

### 综合资源对照（run-metrics.sh，synth -flatten 完全降级后 stat）

| 写法 | 状态触发器 | 总单元格 | 线网比特 |
|---|---|---|---|
| 显式 binary | 3 | 45 | 48 |
| 显式 one-hot | 6 | 32 | 35 |
| 无属性 auto（synth 启发式选 one-hot） | 6 | 32 | 35 |
| 手工 one-hot | 6 | 32 | 35 |

binary 省下 3 个触发器，却要付出次态编码与状态译码组合逻辑，总门数反而更多；这只小 FSM 上 one-hot 综合面积更小。auto 与显式 one-hot 网表同构，解释了无属性设计为何也落到 6 个触发器。

### 等价回归（run-sim.sh）

三档完全降级门级网表（binary / one-hot / auto）与 RTL 参考在同一条 256 拍 LFSR 激励（含一次中途复位）下 `mode` 逐拍一致，手工 one-hot 同样一致，四份均打印 `EQUIV PASS`。

## 复现

```bash
# 识别/重编码/encfile/识别边界（证据日志 run1）
docker run --rm -v "$PWD":/work -w /work geek-eda:0.4-flow bash run-flow.sh
# 漏 proc 的静默空转与 opt 告警对照（证据日志 run4）
docker run --rm -v "$PWD":/work -w /work geek-eda:0.4-flow bash run-noproc.sh
# 四写法 synth -flatten 资源对照（证据日志 run2）
docker run --rm -v "$PWD":/work -w /work geek-eda:0.4-flow bash run-metrics.sh
# 门级网表生成 + 256 拍等价回归（证据日志 run3）
docker run --rm -v "$PWD":/work -w /work geek-eda:0.4-flow bash run-sim.sh
# 资源对照 SVG（需本机 matplotlib 虚拟环境）
python3 plot-metrics.py
```
