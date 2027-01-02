# RM3 · Zicsr 最小 CSR 与 M 模式 trap/mret 闭环（RV64IM + Zicsr）

配套站点文章：`/soc-qemu/geek-soc-rtl-rm3-csr-trap.md`（geek-doc.cn，RTL 处理器轨第三次实现）。

范围：在 RM2（RV64I 50 条 + `fence` + RV64M 8 条，单周期核）基础上补齐 **Zicsr 6 条**（`csrrw`/`csrrs`/`csrrc`/`csrrwi`/`csrrsi`/`csrrci`）、最小 M 模式 CSR 寄存器组、`ecall`/`ebreak`/非法指令陷入与 `mret` 返回，并可通过软件写 `mip`/`mie` 验证一条最小中断陷入路径。**不实现** A/C、Zifencei、S/U 特权级、委托（`mideleg`/`medeleg`）、Sv39、`mtvec` vectored 模式、PMP、CLINT/PLIC/UART，详见 `rtl/rm3_core.sv` 顶部注释与 `geek-soc/rtl/spec/BOUNDARY.md`。

## CSR 地址表与字段语义

| CSR | 地址 | 属性 | 实现口径 |
|---|---|---|---|
| `mstatus` | `0x300` | RW（WARL） | MIE=bit3、MPIE=bit7 可写；MPP=bit12:11 硬连线 `2'b11`（M 态）；复位值 `0x1880`（MPIE=1、MPP=M）。陷入：`MPIE ← MIE; MIE ← 0`；`mret`：`MIE ← MPIE; MPIE ← 1`。其余位硬连线 0 |
| `mie` | `0x304` | RW | 写掩码 `0x880`：仅 MTIE(bit7) 与 MEIE(bit11) 实现；MSIE(bit3) 等其余位硬连线 0 |
| `mtvec` | `0x305` | RW（WARL） | 仅 DIRECT 模式：写入时低 2 位强制清零，陷入跳 `{mtvec[63:2], 2'b00}`；vectored 模式未实现 |
| `mscratch` | `0x340` | RW | 64 位通用暂存；固件用它保存陷入上下文指针 |
| `mepc` | `0x341` | RW（WARL） | 陷入时写入故障指令 PC（中断时写入下一条将执行指令的 PC）；低 2 位清零；`mret` 跳 `mepc`（固件负责同步异常 +4） |
| `mcause` | `0x342` | RW（WARL） | 陷入时硬件覆盖：中断置 bit63 + 原因码（MTIP=7、MEIP=11），同步异常置 11(`ecall`)、3(`ebreak`)、2(非法指令)、4/6(访存非对齐)；软件写掩码 `0x800000000000000F` |
| `mtval` | `0x343` | RW | 非法指令陷入记录零扩展的 32 位指令字 `{32'd0, inst}`；非对齐访存记录故障地址；`ecall`/中断置 0 |
| `mip` | `0x344` | RW（WARL） | 写掩码 `0x880`：仅 MTIP(bit7) 与 MEIP(bit11) 可由软件置位，用来验证中断陷入路径；无外部中断线，没有 CLINT/PLIC |
| `mhartid` | `0xf14` | RO | 常数 0 |
| `cycle` | `0xc00` | RO | `cycle_cnt`，复位释放后每个时钟沿递增（周期计数） |
| `instret` | `0xc02` | RO | 退休指令计数：正常指令提交与 `mret` 各 +1；陷入检测周期与 `ST_TRAP` 周期不递增 |

未列入上表的 CSR 地址一律触发非法指令陷入（cause=2，`mtval` 记录指令字）；对只读 CSR 发起写操作同样触发 cause=2。

## Zicsr 与陷入/返回语义

- `csrrw`/`csrrwi` 无条件写 CSR，`rd=x0` 只抑制读而不抑制写；`csrrs`/`csrrsi`/`csrrc`/`csrrci` 在 `rs1=0` 或 `zimm=0` 时不写 CSR，仅读数；立即数形式为 5 位零扩展 `zimm`。
- 同步异常优先级：`ecall`(11) > `ebreak`(3) > 非法指令(2) > load 非对齐(4) > store 非对齐(6)；中断只在 `mstatus.MIE=1 && (mie & mip) != 0` 时于 `ST_FETCH` 指令边界触发，同步异常优先于中断；同时置位时 MTIP(7) 优先于 MEIP(11)。
- 陷入处理用三态多拍状态机（Verilog-2001 可综合）：

| 状态 | 行为 | 是否退休指令 |
|---|---|---|
| `ST_FETCH` | 正常一拍取指/译码/执行/写回；若检出同步异常或待决中断，同拍写 `mepc`/`mcause`/`mtval` 并迁移 `MPIE←MIE; MIE←0`，转 `ST_TRAP`；若检出 `mret`，转 `ST_MRET` | 正常指令与 `mret` 否（`mret` 在 `ST_MRET` 退休）；陷入检测拍否 |
| `ST_TRAP` | 下一拍 `PC ← {mtvec[63:2], 2'b00}`，回 `ST_FETCH` | 否 |
| `ST_MRET` | 下一拍 `PC ← {mepc[63:1], 1'b0}`，`MIE ← MPIE; MPIE ← 1`，`instret + 1`，回 `ST_FETCH` | 是 |

因此 `INSTRET` 与 `CYCLES` 不再保持 RM2 的 1:1（差 1 拍）关系。实测 `INSTRET 2355 / CYCLES 2378`，满足 `CYCLES − INSTRET = −1 + 2×TRAPS + MRETS = −1 + 2×8 + 8 = 23`（`−1` 是与 RM2 相同的 testbench 复位/finisher 计数偏置；每次陷入占 2 个非退休周期，每次 `mret` 占 1 个非退休周期）。

## 签名 ABI

完整继承 RM0/RM1/RM2：签名块 `0x80010000`，头 5 字 `[magic][tests][passes][fails][done]`，`+40 + 32*id` 为每项 `[id][pass][got][exp]`，finisher `0x00100000` 写 `0x00425555 → exit 66`（任一 FAIL 写 `0x00015555 → exit 1`）。仅 magic 升版为 `0x524D335350524F42`（`"RM3SPROB"`），`tests=129`（79 项 RV64IM 回归 + 49 项 CSR/trap 新增，跳过 T41 的 `fence.i`）。因 129 项签名记录占 `0x8028` 字节，链接脚本把 `.rodata` 抬到 `0x8001C000`。

## 目录与复跑

- `rtl/rm3_core.sv`：可综合 Verilog-2001 核，保留 RM2 全部端口，新增 `mcause_o[63:0]` 与 `trap_event_o` 观测口。
- `tb/rm3_tb.sv`：128 KiB 小端组合读 SRAM，记录 `TRAP_EVENT`、转储签名块、截获 finisher。
- `tb/rm3_red_tb.sv`：把同一份 RM3 固件跑在旧 RM2 核上，验证 Zicsr 缺失导致 illegal cause=2。
- `firmware/rm3_probe.S`、`firmware/link.ld`：129 项定向探针（T1–T80 与 RM2 逐 ID 同值回归；T81–T129 覆盖 6 条 Zicsr、CSR 掩码、`mstatus` 位迁移、`ecall`/`mret`、只读 CSR 与非法编码陷入、软件注入 MTIP 中断）。
- `scripts/gen_hex.py`：`firmware.bin` → 64 位字 `firmware.hex`。
- `results/green.log`、`results/rtl-signature.hex`、`results/red.log`、`results/verilator-lint.log`、`results/yosys-synth.log`。

```sh
riscv64-elf-as -march=rv64im_zicsr -mabi=lp64 -mno-relax -o build/probe.o firmware/rm3_probe.S
riscv64-elf-ld -T firmware/link.ld -o build/firmware.elf build/probe.o
riscv64-elf-objcopy -O binary build/firmware.elf build/firmware.bin
python3 scripts/gen_hex.py firmware build/firmware.bin build/firmware.hex
iverilog -g2001 -o build/rm3_tb.vvp tb/rm3_tb.sv rtl/rm3_core.sv
vvp build/rm3_tb.vvp | tee results/green.log
# 红测对照（RM2 核无 Zicsr/trap）
iverilog -g2001 -o build/rm3_red_tb.vvp tb/rm3_red_tb.sv ../rm2-m-core/rtl/rm2_core.sv
vvp build/rm3_red_tb.vvp | tee results/red.log
verilator --lint-only --Wall --top-module rm3_core rtl/rm3_core.sv | tee results/verilator-lint.log
yosys -p "read_verilog -defer rtl/rm3_core.sv; hierarchy -check -top rm3_core; proc; opt; check -assert; stat" | tee results/yosys-synth.log
```

## 实测结果

- 绿测（RM3 核）：`SIGNATURE_SUMMARY tests=129 passes=128 fails=0`、`INSTRET 2355 CYCLES 2378 TRAP_EVENTS 8`、`RM3_EXIT_CODE 66`；8 次陷入依次为 `ecall`(11)×2、非法指令(2)×4（未实现 CSR `0x777`、写只读 `mhartid`、非法 `funct7`、非法 opcode）、`ebreak`(3)×1、中断 `0x8000000000000007`×1。
- 红测（RM2 核跑同一固件）：79 项 RV64IM 回归全过，`ILLEGAL pc=0x0000000080001844 cause=2`（首条 `csrrw zero, mscratch, t0`），`INSTRET 1307 CYCLES 1307`、`RED_EXIT_CODE 2`。
- 多工具：Icarus Verilog 13.0 `-g2001` 零 "sorry" 告警；Verilator 5.054 `--lint-only --Wall` 零告警；Yosys 0.47 `check -assert` 通过（仅寄存器堆展开为寄存器列表的常规提示）。

## 边界与未实现清单

A/C/Zifencei 扩展、S/U 特权级与 `sret`/`mideleg`/`medeleg`/`satp`、Sv39 分页、`mtvec` vectored 模式、PMP、非对齐访存硬件支持、HPM 计数器、CLINT/PLIC/UART 与外部中断线、多hart 与 NMI、真实时序收敛（组合读 SRAM 假设）均不在本里程碑范围。JTAG/调试 CSR 同样未实现。
