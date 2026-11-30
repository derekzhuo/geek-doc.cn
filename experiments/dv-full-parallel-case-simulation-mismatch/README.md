# full_case / parallel_case 仿真与综合差异实验

**对应教程**：https://geek-doc.cn/chip-design/verification/dv-full-parallel-case-simulation-mismatch.html（上线后生效）

这个最小实验比较 `full_case` 与 `parallel_case` 注释加入前后的 RTL 仿真和 Yosys 综合结果，并在去掉指令、补全分支或明确优先级后复跑。

## 文件

- `full_case_base.v`：未覆盖 `10/11` 的 `case`，RTL 会保持旧输出。
- `full_case_directive.v`：同一代码加 `// synopsys full_case`。
- `full_case_fixed.v`：删除指令并增加 `default: y = 0`。
- `parallel_case_base.v`：`req[0]` 与 `req[1]` 可同时命中，仿真采用书写顺序。
- `parallel_case_directive.v`：同一代码加 `// synopsys parallel_case`。
- `parallel_case_fixed.v`：删除指令，以默认赋值和 `if-else` 明确优先级。
- `tb_case_directives.v`：四态 RTL 检查、二态网表对照及独立参考模型。
- `results/`：六个综合报告及四种仿真运行的原始输出。

## 运行

需要 Icarus Verilog、Yosys 和 `yosys-config`：

```bash
bash -x ./run.sh
```

脚本自动定位 Yosys 的 `simcells.v`。非标准安装位置可显式指定：

```bash
YOSYS_SIMCELLS=/path/to/share/yosys/simcells.v bash -x ./run.sh
```

两个故障测试由 `$fatal(1)` 结束，原始 `vvp` 退出码均为 1；这是预期检出，不应被当成脚本异常。修复后的 RTL 与网表测试退出码均为 0，整个脚本最终也返回 0。脚本会检查关键差异向量、差异计数和综合器识别指令的警告，避免把任意失败当成预期故障。

## 结果摘要

- RTL 中基线与加指令版本的输出完全相同，证明这些注释没有改变 Icarus 的仿真行为；不完整 `case` 的六个定向向量与参考规格不同。
- Yosys 0.47 明确报告识别了两种注释。`full_case` 版本不再推断锁存器；综合网表在 `sel=10/11` 与无指令网表不同。
- `parallel_case` 版本从两级 `$mux` 变成一级；在 `req=11` 时，无指令网表输出 0，加指令网表输出 1。
- 修复版 RTL 对本文四态向量全部通过；修复版网表对四个二态输入全部通过。

综合会把未指定值或含 `X/Z` 的 case 项当作无关项处理，因此网表的通过判定只覆盖二态输入。日志仍打印其余四态观察值，但不据此宣称综合后四态等价。

清理编译中间物：

```bash
rm -rf build
```

`results/` 保存本次运行记录，下一次执行会重新生成。
