# yosys-proc-dlatch-select-audit

**对应教程**：<https://geek-doc.cn/chip-design/intermediate/yosys-proc-dlatch-select-audit.html>

用同一块 4 位组合通路比较漏赋值与完整赋值的 `always_comb`，在 `proc` 后用 `select t:$dlatch`、`dump` 和 `stat` 审计锁存器选择集。重点是从 `Q/D/EN` 连接回查 RTL，而不是只统计单元总数。

## 文件

- `incomplete.sv`：`data_o` 在 `req=0` 时漏赋值，`valid_o` 始终完整赋值。
- `complete.sv`：只增加 `data_o = 4'h0` 默认赋值，其余接口与条件不变。
- `native_incomplete.ys`：保留 `always_comb` 的原生检查，复现 Yosys 0.33 的拒绝行为。
- `incomplete.ys`：显式移除进程上的 `always_comb` 属性后继续 `proc`，仅用于观察若生成网表时的 `$dlatch` 选择集，并输出输入锥和 SVG。
- `complete.ys`：正常执行 `proc`，用 `select -assert-none t:$dlatch` 验证选择集为空。
- `assert_dump.py`：解析输入锥 RTLIL，要求恰好一个 `$dlatch`，并逐项断言 `WIDTH=4`、`Q=\data_o`、D 与 `\data_i` 等名、EN 与 `\req` 等名；不匹配即退出 1，不依赖自动实例名。
- `mutant_wrong_data.sv` / `.ys`：把有效分支改为 `data_o=~data_i` 的真实变异，用于证明只数单元会漏掉的错误会被 D 断言拒绝。
- `run.sh` / `Makefile`：运行三条主路径和变异路径，核对预期退出码、精确端口、空集和 SVG。
- `results/`：Yosys 0.33 的真实日志、输入锥 RTLIL、DOT 与 SVG；`run1.log` 是完整合并记录。

## 复现

本机安装 Yosys、Graphviz 与 Python 3 后，在本目录执行：

```bash
make run
```

也可以在与本次记录相同的镜像中运行：

```bash
docker run --rm -v "$PWD:/work" -w /work geek-eda:0.2 bash run.sh
```

脚本会返回成功，因为第一轮“退出码必须为 1”和变异断言“必须拒绝”本身就是预期结果。主路径与变异路径的语义分别是：

| 脚本 | 预期退出码 | 预期选择集 |
|---|---:|---|
| `native_incomplete.ys` | 1 | `proc` 中止，尚无可选网表 |
| `incomplete.ys` | 0 | 恰好 1 个 4 位 `$dlatch` |
| `complete.ys` | 0 | 空集，由 `select -assert-none` 保证 |
| `mutant_wrong_data.ys` | 0 | 仍有 1 个 4 位 `$dlatch`，但 D 来自反相逻辑 |
| 变异后的 `assert_dump.py` | 1 | `D=\data_i` 断言失败，证明检查有效 |

## 本次结果

工具为 `Yosys 0.33 (git sha1 2584903a060)`，容器镜像为 `geek-eda:0.2`。漏赋值网表审计选中一个 `WIDTH=4` 的 `$dlatch`，精确断言确认 `Q=\data_o`、D 等名为 `\data_i`、EN 等名为 `\req`。输入锥中的内部名字本身不能证明存在反相器，脚本因此解析 RTLIL `connect` 别名，而不是硬编码 `$auto...` 实例名。完整赋值版本的选择集为空。变异版把 D 接到 `~data_i`，单元数量和位宽不变，但断言以退出码 1 拒绝；主流程末尾为 `RESULT: PASS`，变异检查为 `MUTATION_CHECK: PASS`。

`incomplete.ys` 中的 `setattr -unset always_comb p:*` 是教学审计的显式降级步骤，会关闭该版本对 `always_comb` 的前端保护，不能搬进正常发布流程。工程修复应修改 RTL 并复跑空集断言，而不是删除这个属性。
