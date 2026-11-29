# SR 锁存器状态保持自检与故障注入

**对应教程**：https://geek-doc.cn/chip-design/verification/dv-sr-latch-state-hold-check.html

这个最小工程用同一组定向激励验证高有效 NOR SR 锁存器的置位、复位、保持和 Q/QN 互补关系。`tb_sr_latch.sv` 使用独立输入规格计算期望值，不以 DUT 输出反推期望；编译宏 `FAULT_QN_STUCK` 将 QN 固定为 0，用来证明检查器确实会失败。

## 运行

需要 Icarus Verilog 13.0（使用 `-g2012` 编译）。

```bash
make run
```

命令依次执行正常模型与故障模型。正常模型必须退出 0，故障模型必须由 `$fatal` 退出 1；只有这两个条件同时满足，`make run` 才以 0 结束。故障版的失败是预期结果，不需要把它改成通过。

单独复跑可以使用：

```bash
iverilog -g2012 -Wall -s tb_sr_latch -o build/normal.vvp sr_latch.v tb_sr_latch.sv
vvp build/normal.vvp +vcd=results/normal.vcd

iverilog -g2012 -Wall -DFAULT_QN_STUCK -s tb_sr_latch -o build/fault.vvp sr_latch.v tb_sr_latch.sv
vvp build/fault.vvp +vcd=results/fault.vcd
```

## 本次结果

运行日期为 2026-11-30，正常模型 10 个检查点全部通过，故障模型在同组激励下得到 10 条错误记录并退出 1。错误记录数不是失败向量数：同一个检查点可能同时违反 Q、QN 和互补关系。

```bash
TEST_PASS checks=10 errors=0
NORMAL_EXIT=0
FATAL: tb_sr_latch.sv:100: TEST_FAIL checks=10 errors=10
       Time: 40000  Scope: tb_sr_latch
FAULT_EXIT=1
REGRESSION_PASS normal exited 0; injected fault exited 1 as expected
```

`results/normal.log`、`results/fault.log` 和 `results/exit_codes.txt` 保存原始结果；`results/normal.vcd` 与 `results/fault.vcd` 保存两份波形。运行 `make clean` 会删除这些生成物，再次 `make run` 可重建。

## 文件

- `sr_latch.v`：带 1 ns 教学门延迟的 NOR 锁存器，以及可选 QN 恒零故障。
- `tb_sr_latch.sv`：10 个定向检查点、独立规格模型、四态比较和退出判定。
- `run.sh`：两组编译仿真、日志保存和退出码核对。
- `Makefile`：统一入口 `make run`。

实验只覆盖 `00/01/10` 三种合法输入，不覆盖 `S=R=1` 的非法输入恢复，也不把教学门延迟当作真实器件的建立、保持或传播延迟签核。
