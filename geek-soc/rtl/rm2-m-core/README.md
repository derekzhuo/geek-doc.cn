# RM2 · RV64IM 单周期处理器核（RV64M 整数乘除扩展）

配套站点文章：`/soc-qemu/geek-soc-rtl-rm2-m-core.md`（geek-doc.cn，RTL 处理器轨第二次实现）。

范围：在 RM1 的 RV64I 50 条基础整数指令 + `fence`（NOP）之上，新增 RV64M 8 条整数乘除指令（`mul`、`mulh`、`mulhsu`、`mulhu`、`div`、`divu`、`rem`、`remu`）；`ecall`/`ebreak` 仍按非法指令处理。不实现 A、C、Zicsr/Zifencei、M/S/U 特权级、trap、Sv39 与 CLINT/PLIC/UART，详见 `rtl/rm2_core.sv` 顶部注释与 `geek-soc/rtl/spec/BOUNDARY.md`。

## 目录

- `rtl/rm2_core.sv`：可综合 Verilog-2001 单周期核，端口契约与 `rm1_core` 完全一致（Harvard 风格取指/数据端口、8 位字节使能、非法指令与 `instret` 观测口）。乘法用单个 64×64→128 无符号积加有符号修正项；除法用幅值除 + 符号恢复，并显式实现除零与 `INT64_MIN / -1` 溢出语义。
- `tb/rm2_tb.sv`：128 KiB 小端 SRAM，`$readmemh` 加载与 QEMU 同 ABI 的裸机二进制，截获 finisher `0x00100000` 后转储签名块并 `$finish`。
- `tb/rm2_red_tb.sv`：红测对照平台，把同一份 RV64IM 固件跑在旧 RM1（仅 RV64I）核上，首条 M 指令必然 illegal（cause=2）。
- `firmware/rm2_probe.S`、`firmware/link.ld`：79 项定向探针（T1–T40、T42–T55 为 RM1 54 项全回归，T56–T80 为 25 项 RV64M 新用例），签名块 `0x80010000`，退出码 66 表示全过。`.rodata` 抬到 `0x80011000`，避免与 79 项的签名记录重叠。
- `scripts/gen_hex.py`：`firmware.bin` ↔ 64 位字 `firmware.hex` 转换。
- `results/green.log`、`results/rtl-signature.hex`：实测 `tests=79 passes=79 fails=0`、`INSTRET 1321 CYCLES 1320`、`RM2_EXIT_CODE 66`。
- `results/red.log`：旧 RM1 核红测，`ILLEGAL pc=0x80001074 cause=2`、`RED_EXIT_CODE 2`。
- `results/verilator-lint.log`、`results/yosys-synth.log`：Verilator 5.054 `--lint-only --Wall` 零告警；Yosys 0.47 综合检查通过（`check -assert`）。

## 签名 ABI 兼容性

签名块基址 `0x80010000`、每条 32 字节 `[id][pass][got][exp]` 固定偏移、头 5 字布局、finisher `0x00100000` 与 `0x00425555 → exit 66` 全部沿用 RM0/RM1，故同一解析器可直接复用；仅 `+0` magic 由 `"RM1SPROB"`（`0x524D315350524F42`）升版为 `"RM2SPROB"`（`0x524D325350524F42`）以标识 RV64IM 探针版本，`tests` 由 54 增至 79。

## 复跑

```sh
riscv64-elf-as -march=rv64im -mabi=lp64 -mno-relax -o build/probe.o firmware/rm2_probe.S
riscv64-elf-ld -T firmware/link.ld -o build/firmware.elf build/probe.o
riscv64-elf-objcopy -O binary build/firmware.elf build/firmware.bin
python3 scripts/gen_hex.py firmware build/firmware.bin build/firmware.hex
iverilog -g2001 -o build/rm2_tb.vvp tb/rm2_tb.sv rtl/rm2_core.sv
vvp build/rm2_tb.vvp | tee results/green.log
# 红测对照（RM1 核，需 SystemVerilog 模式以兼容 rm1_core.sv 的 always_comb）
iverilog -g2012 -o build/rm2_red_tb.vvp tb/rm2_red_tb.sv ../rm1-core/rtl/rm1_core.sv
vvp build/rm2_red_tb.vvp | tee results/red.log
verilator --lint-only --Wall --top-module rm2_core rtl/rm2_core.sv | tee results/verilator-lint.log
yosys -p "read_verilog -defer rtl/rm2_core.sv; hierarchy -check -top rm2_core; proc; opt; check -assert; stat" | tee results/yosys-synth.log
```

## 边界

单周期组合读 SRAM 假设不代表真实 SoC 访存时序；64 位乘除全组合实现使关键路径显著长于 RM1，频率收敛需留到多周期/流水里程碑；`illegal` 检测有观测但无 trap 向量；本卡未另跑 QEMU 同一精简探针，共享 ABI 的 QEMU 双目标证据来自 RM0。
