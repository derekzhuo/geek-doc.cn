# PISO 位序、ready/valid 反压与背靠背装帧

**对应教程**：https://geek-doc.cn/soc-qemu/components/parallel-serial-shift-register.html

这个实验验证并行输入、串行输出模块的三个接口行为：

- `LSB_FIRST=0` 时先输出最高位，`LSB_FIRST=1` 时先输出最低位；
- `out_valid && !out_ready` 时，当前输出位保持不变；
- 最后一位被接收的同拍允许装入下一帧，`in_ready` 提前拉高，避免帧间额外空泡。

## 文件

- `rtl/piso_stream.sv`：PISO 主体，`FAULT_MODE=0` 为正常行为；`1` 注入未就绪仍移位，`2` 注入位序接反，仅用于验证测试平台。
- `tb/tb_piso_stream.sv`：随机 `in_valid` 与 `out_ready` 激励、独立期望位队列、反压稳定性检查和覆盖计数。
- `run.sh`：两个位序各跑三个随机种子，再验证两个故障均被测试平台拒绝。
- `results/`：实际仿真日志。

## 复现

需要 Icarus Verilog 13.0 或兼容的 SystemVerilog 仿真器：

```bash
make run
```

也可以单独运行一组：

```bash
iverilog -g2012 -Wall -s tb_piso_stream \
  -Ptb_piso_stream.LSB_FIRST=0 \
  -o build/piso.vvp rtl/piso_stream.sv tb/tb_piso_stream.sv
vvp build/piso.vvp +SEED=193a74bd
```

正常结束时应看到 `24` 帧、`192` 个输出位、`errors=0` 和 `RESULT PASS`。测试平台还要求至少出现一次反压和一次背靠背装帧，否则直接判失败。随机段每轮最多等待 20000 个时钟，不包含亚稳态建模，也不替代完整的时序、复位或 CDC 验证。
