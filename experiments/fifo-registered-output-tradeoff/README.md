# FIFO 输出寄存器取舍实验

**对应教程**：[FIFO 输出寄存的取舍：路径边界、1 拍延迟与 9 个单元的实测代价](https://geek-doc.cn/chip-design/kits/fifo-registered-output-tradeoff.html)

同一套深度 16、位宽 8 的双时钟异步 FIFO，只通过 `OUT_REG` 改变读出口：

- `OUT_REG=0`：请求沿把读指针存入 `raddr`，异步读存储体组合驱动 `rdata`，`rvalid` 在请求后一拍拉高。
- `OUT_REG=1`：在组合返回之后增加 8 位 `rdata_reg`，并增加一级 `rvalid` 延迟。
- 写侧、格雷码同步、满空判定、读指针更新和请求接收逻辑保持一致。

## 复现

依赖：Icarus Verilog 13.0、Yosys 0.47。

```bash
make sim
make synth
```

也可以分别指定日志路径：

```bash
bash scripts/run_sim.sh results/sim.log
bash scripts/run_synth.sh results
```

仿真中 `wclk` 周期为 10 ns，`rclk` 周期为 14 ns。先连续写入 A–H，再连续发出 8 个读请求。两个变体都按序返回全部数据；直接返回的请求响应延迟为 1 个 `rclk`，输出寄存后为 2 个 `rclk`。连续响应的首末间隔都为 7 拍，说明在下游每拍都接收时，额外一级寄存器不降低稳态吞吐。

## 综合结果

Yosys generic `synth` 后的完整 FIFO：

| 变体 | 总 cell | 触发器类 cell | 其余组合及辅助 cell |
|---|---:|---:|---:|
| 直接返回 | 569 | 173 | 396 |
| 输出寄存 | 578 | 182 | 396 |

其中新增的是 8 位数据寄存器和 1 位 valid 延迟。`$scopeinfo` 辅助 cell 在两个版本中各 1 个，因此若只统计组合逻辑，两者均为 395。

`synth_ice40` 映射结果：

| 变体 | 总 cell | SB_LUT4 | 触发器类 cell |
|---|---:|---:|---:|
| 直接返回 | 343 | 161 | 173 |
| 输出寄存 | 353 | 162 | 182 |

该存储模型被展开为寄存器，没有推断成 Block RAM。以上数字只适用于本实验的深度、位宽、复位和综合流程，不能换算成硅面积或其他 FPGA 器件的利用率。

## 时序结论边界

实验没有提供工艺延迟库和完整 SDC，因此不报告纳秒级 slack 或 fmax。功能仿真的 10 ns / 14 ns 只是时钟激励，不是时序约束。

新增寄存器切断的是 `rdata_reg Q → FIFO 输出 → 下游组合逻辑` 这一段；`raddr → 存储体读出 mux → rdata_reg D` 仍然存在。若关键路径在指针比较、满空判定或存储体读出内部，增加这一级不会自动提高整个 FIFO 的最高频率。

本实验使用 `rvalid` 且假设下游每拍接收。若接口带 `ready` 反压，不能在下游停住时无条件覆盖输出寄存器；需要输出保持或 skid buffer，并让内部弹出/预取受可接收条件控制。

## 目录

- `rtl/fifo_output_reg_variants.v`：双时钟 FIFO 与两种读出口。
- `tb/tb_output_reg.v`：双变体同激励、顺序与延迟自动检查。
- `scripts/run_sim.sh`：编译、仿真并保存日志。
- `scripts/run_synth.sh`：generic 与 iCE40 综合并保存日志。
- `results/`：2026-12-19 的完整仿真和综合输出。
