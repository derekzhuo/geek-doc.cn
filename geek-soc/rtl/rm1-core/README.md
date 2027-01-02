# RM1 · RV64I 单周期处理器核

配套站点文章：`/soc-qemu/geek-soc-rtl-rm1-core.md`（geek-doc.cn，RTL 处理器轨第一块实现）。

范围：RV64I 基础整数 50 条指令 + `fence`（NOP），`ecall`/`ebreak` 按非法指令处理；不实现 M/A/C、Zicsr/Zifencei、M/S/U 特权级、trap、Sv39 与外设，详见 `rtl/rm1_core.sv` 顶部注释与 `geek-soc/rtl/spec/BOUNDARY.md`。

## 目录

- `rtl/rm1_core.sv`：可综合单周期核，Harvard 风格取指/数据端口，8 位字节使能，非法指令观测口。
- `tb/rm1_tb.sv`：128 KiB 小端 SRAM，`$readmemh` 加载与 QEMU 相同的裸机二进制，截获 finisher `0x00100000` 后转储签名块并 `$finish`。
- `firmware/rm1_probe.S`、`firmware/link.ld`：54 项定向指令探针（T1–T40、T42–T53、T54、T55），签名块 `0x80010000`，退出码 66 表示全过。
- `scripts/gen_hex.py`：`firmware.bin` ↔ 64 位字 `firmware.hex` 转换。
- `results/green.log`、`results/rtl-signature.hex`：实测 `tests=54 passes=54 fails=0`、`INSTRET 848 CYCLES 847`、`RM1_EXIT_CODE 66`。

## 复跑

```sh
python3 scripts/gen_hex.py firmware build/firmware.bin build/firmware.hex
iverilog -g2001 -o build/rm1_tb.vvp tb/rm1_tb.sv rtl/rm1_core.sv
vvp build/rm1_tb.vvp | tee results/green.log
```

## 边界

单周期组合读 SRAM 假设不代表真实 SoC 访存时序；`illegal` 检测有观测但本卡未产出单独非法指令红测日志；本卡未另跑 QEMU 同一精简探针，共享 ABI 的 QEMU 双目标证据来自 RM0。
