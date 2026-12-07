# flow-yosys-equiv-opt-pass-debug

**对应教程**：https://geek-doc.cn/eda/flow-yosys-equiv-opt-pass-debug.html

用 Yosys 0.33 的 `equiv_opt` 给优化 pass 套上形式等价验证：同一只含寄存器的 8 位使能累加器 `acc` 作为基准设计，`equiv_opt` 自动复制一份 miter，在 gate 侧执行指定 pass 后用 `equiv_make / equiv_induct / equiv_status` 证明两侧等价。两档真实优化通过，一处故意写错的自定义 techmap 映射被当场拦下。

| 脚本 | gate 侧执行的 pass | 预期 | 实测 |
|---|---|---|---|
| `pass_opt.ys` | `opt` | 等价，退出码 0 | 8 个 `$equiv` 全部 proven，`Equivalence successfully proven!` |
| `pass_opt_full.ys` | `opt -full` | 等价，退出码 0 | 8 个 `$equiv` 全部 proven |
| `fail_wrong_map.ys` | `techmap -map wrong_add.map.v`（把 `$add` 映成减法） | 不等价，退出码 1 | 7 个 `$equiv` unproven，仅 `sum[0]` proven，`equiv_status -assert` 报错 |
| `cex_tb.v` | iverilog 仿真反例 | 加法/减法版同激励下发散 | 第 1 个使能周期起 4 拍全部 DIVERGE（1/2/3/4 对 255/254/253/252） |

形式结果与仿真反例互相印证：加法与减法的最低位都是 `A ^ B`，所以 `sum[0]` 被证明等价、仿真里两侧最低位序列也相同；其余 7 位归纳证明失败，仿真从第一拍就发散。`equiv_opt` 的证明只对当前设计展开深度与 miter 结构负责，不代表对任意规模设计的通用保证。

## 复现

需要 Docker 镜像 `geek-eda:0.4-flow`（Yosys 0.33 + Icarus Verilog 12.0）：

```bash
# 两档优化等价证明 + iverilog 反例，全过，退出码 0
docker run --rm -v "$PWD":/work -w /work geek-eda:0.4-flow bash run.sh

# 故意错误的 techmap：7 个等价点无法证明，yosys 退出码 1
docker run --rm -v "$PWD":/work -w /work geek-eda:0.4-flow yosys -s fail_wrong_map.ys
```

宿主机上也可以直接 `make run`（通过）与 `make fail`（预期非零，Makefile 已用 `-` 忽略）。

## 文件

- `acc.v`：带同步复位与使能的 8 位累加器，含时序逻辑的小设计
- `pass_opt.ys` / `pass_opt_full.ys`：`equiv_opt -assert opt` 与 `equiv_opt -assert opt -full`
- `fail_wrong_map.ys`：`equiv_opt -assert techmap -map ...`，验证错误 pass 怎样被拦下
- `wrong_add.map.v`：故意写错的 techmap 模板，把 `$add` 单元映射为 `A - B`
- `cex_tb.v`：iverilog 反例测试台，同激励并排跑加法版与减法版
- `run.sh`：容器内一键复现三档证据，逐条打印退出码
- `Makefile`：宿主机 docker 封装目标 `run` / `fail` / `clean`
