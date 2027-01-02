# RM5 · RV64C 压缩指令扩展（RV64IMAC 基础整数指令集落地）

配套站点文章：`/soc-qemu/geek-soc-rtl-rm5-compressed.md`（geek-doc.cn，RTL 处理器轨第五次实现）。

在 [RM4（RV64IM + 最小 Zicsr/trap + RV64A）](../rm4-a-atomics/README.md) 基础上补齐 **RV64C（Compressed，16 位压缩指令扩展）**，使 [RM0 RV64IMAC 规格矩阵](../spec/BOUNDARY.md) 的基础整数指令集在 RTL 上完整落地。签名块 `0x80010000`、finisher `0x00100000` / `0x00425555 → exit 66`、端口语义与 trap/mret 状态机全部继承 RM4；不实现 Zifencei、S/U 特权级、Sv39 分页、PMP、CLINT/PLIC/UART（留 RM6+）。

## 取指方案与硬件成本

RV64C 把指令对齐（IALIGN）从 32 位放宽到 16 位：取指长度由 `inst[1:0]` 判定，`!= 2'b11` 为 16 位压缩指令（`PC += 2`），等于 `2'b11` 为 32 位普通指令（`PC += 4`）。混编时 32 位指令可能从任意半字边界起步，跨越 32 位边界（`pc[2:1]=1`）甚至 64 位边界（`pc[2:1]=3`），因此不能再用「按 4 字节对齐读一个 32 位字」的旧取指口。

本核采用**单口 128 位对齐双字取指 + 4:1 半字选择组合逻辑**：

- `imem_addr_o = {pc[63:3], 3'b000}`（8 字节对齐）；`imem_rdata_i[127:0] = {W1, W0}`，其中 `W0` 是 `imem_addr_o` 处的 64 位字，`W1` 是紧随其后的 64 位字。
- 由 `pc[2:1]` 从 128 位窗口里选出当前半字 `hw0`（4 个 16 位候选）与相邻半字 `hw1`：`pc[2:1]=0/1/2/3` 分别对应 `W0[15:0]/W0[31:16]/W0[47:32]/W0[63:48]` 作为 `hw0`，`hw1` 依次后移一个半字；`pc[2:1]=3` 时 `hw1 = W1[15:0]`。
- `is_c = (hw0[1:0] != 2'b11)`；原始指令 `inst = is_c ? {16'd0, hw0} : {hw1, hw0}`；`inst_len = is_c ? 2 : 4`。
- **组合解压器**把每条合法 16 位 RV64C 指令展开为等价的 32 位 RV64I 指令 `inst_eff`，再送入 RM4 原有译码器/ALU/CSR/访存通路，不新增第二条执行数据通路。

硬件成本：相比 RM4 的 32 位单字取指，I-mem 读端口从 32 位扩到 128 位（两次连续 64 位 SRAM 组合读，其中 `W1` 实际只需低 16 位，即 80 位有效数据），增加 1 组 4:1 半字选择器与 1 组 16/32 位拼接器、1 个纯组合 16→32 位解压器；取指仍为**单周期**，无二次取指、无指令缓冲或预取队列。代价是组合取指关键路径变长（多一级选择/解压 MUX），在本项目的组合读 SRAM 单周期模型内可接受；真实 SRAM/缓存实现需把跨边界 32 位取指拆成两拍或加行缓冲。

## PC 步进与 `mepc` 语义一致性

- 正常指令：`pc_next` 默认 `pc + inst_len`；`c.j`/`c.jalr` 等跳转目标最低位清零（与 `jalr` 共用 `(rs1_val + imm_i) & ~64'd1`）。
- `C.JALR`（由 `jalr x1, 0(rs1)` 展开）的写回地址为 `pc + 2`，`C.JR` 不写回；`C.EBREAK` 展开为 `ebreak`，触发 `mcause=3`、`mtval=0`。
- 同步陷入：`mepc_q <= pc`，即故障 16 位/32 位指令的 2 字节对齐起始地址；`mtval` 在压缩指令非法时记录**零扩展的 16 位半字**。`mret` 恢复 `{mepc_q[63:1], 1'b0}`。
- **关键改动**：RM4 的 CSR 写掩码把 `mepc` 低 2 位清零（`{wdata[63:2], 2'b00}`，IALIGN=32）；RV64C 下 IALIGN=16，必须改为 `{wdata[63:1], 1'b0}`，否则陷入处理软件按 2 步进 `mepc` 后写入会被截回 4 字节边界，导致 `C.EBREAK` 反复同一 PC 陷入。探针 T222–T225 正是这条语义的定向回归。

## RV64C 指令表（31 个助记符，按象限）

`quadrant（指令象限）` 由 `inst[1:0]` 划分：`00`=Q0、`01`=Q1、`10`=Q2、`11`=32 位指令。压缩 3 位寄存器号 `rd'/rs1'/rs2'` 映射到 `x8..x15`。

| 象限 | 编码字段 | 指令 | 展开等价形式 / 语义 |
|---|---|---|---|
| Q0 | `funct3=000` | `C.ADDI4SPN` | `addi rd', x2, nzuimm`（10 位非零 4 倍数） |
| Q0 | `funct3=010` | `C.LW` | `lw rd', uimm(rs1')`（0..124，4 字节对齐） |
| Q0 | `funct3=011` | `C.LD` | `ld rd', uimm(rs1')`（0..248，8 字节对齐） |
| Q0 | `funct3=110` | `C.SW` | `sw rs2', uimm(rs1')` |
| Q0 | `funct3=111` | `C.SD` | `sd rs2', uimm(rs1')` |
| Q1 | `funct3=000` | `C.NOP` / `C.ADDI` | `addi rd, rd, sext6`；`rd=x0,imm≠0` 非法 |
| Q1 | `funct3=001` | `C.ADDIW` | `addiw rd, rd, sext6`（RV64 下此编码非 C.JAL） |
| Q1 | `funct3=010` | `C.LI` | `addi rd, x0, sext6` |
| Q1 | `funct3=011, rd=x2` | `C.ADDI16SP` | `addi x2, x2, sext10`（非零） |
| Q1 | `funct3=011, rd≠x2` | `C.LUI` | `lui rd, sext6<<12`（`rd=x0` 或 `imm=0` 非法） |
| Q1 | `funct3=100, [11:10]=00` | `C.SRLI` | `srli rd', rd', shamt6`（`shamt[5]=0` 为 HINT→NOP） |
| Q1 | `funct3=100, [11:10]=01` | `C.SRAI` | `srai rd', rd', shamt6` |
| Q1 | `funct3=100, [11:10]=10` | `C.ANDI` | `andi rd', rd', sext6` |
| Q1 | `funct3=100, [12:10]=011` | `C.SUB`/`XOR`/`OR`/`AND` | `rd' = rd' op rs2'`（`[6:5]` 选操作） |
| Q1 | `funct3=101` | `C.J` | `jal x0, imm12` |
| Q1 | `funct3=110` | `C.BEQZ` | `beq rs1', x0, imm9` |
| Q1 | `funct3=111` | `C.BNEZ` | `bne rs1', x0, imm9` |
| Q2 | `funct3=000` | `C.SLLI` | `slli rd, rd, shamt6`（`shamt[5]=0` HINT） |
| Q2 | `funct3=010` | `C.LWSP` | `lw rd, uimm(sp)`（0..252，`rd=x0` 非法） |
| Q2 | `funct3=011` | `C.LDSP` | `ld rd, uimm(sp)`（0..248，`rd=x0` 非法） |
| Q2 | `funct3=100, [12]=0,[6:2]=0` | `C.JR` | `jalr x0, 0(rd)`（目标 bit0 清零） |
| Q2 | `funct3=100, [12]=0,[6:2]≠0` | `C.MV` | `addi rd, rs2, 0` |
| Q2 | `funct3=100, [12]=1,rd=0,rs2=0` | `C.EBREAK` | `ebreak`：cause=3 |
| Q2 | `funct3=100, [12]=1,rs2=0,rd≠0` | `C.JALR` | `jalr x1, 0(rd)`：写回 `PC+2` |
| Q2 | `funct3=100, [12]=1,rs2≠0` | `C.ADD` | `add rd, rd, rs2` |
| Q2 | `funct3=110` | `C.SWSP` | `sw rs2, uimm(sp)`（0..252） |
| Q2 | `funct3=111` | `C.SDSP` | `sd rs2, uimm(sp)`（0..248） |

保留编码（Q0 `funct3=001/100`、Q1 `C.ADDI16SP` 零立即数、`C.LUI` 零立即数或 `rd=x0`、`CA` 型 `inst[12]=1`、Q2 `funct3=001/101`、`C.BEQZ/BNEZ` 的 `rs1'=x0`、`C.LWSP/C.LDSP` 的 `rd=x0`）一律触发 `mcause=2`，`mtval` 为零扩展的 16 位原始半字；HINT 按规范作为合法 NOP 处理。C 访存/AMO 的自然对齐检查沿用 RV64I 字节使能规则，未对齐分别触发 cause 4/6。

## 签名 ABI 与固件

完整继承 RM0–RM4：签名块 `0x80010000`，头 5 字 `[magic][tests][passes][fails][done]`，`+40 + 32*id` 为每项 `[id][pass][got][exp]`；finisher `0x00100000` 写 `0x00425555 → exit 66`，任一 FAIL 写 `0x00015555 → exit 1`。magic `0x524D355350524F42`（`"RM5SPROB"`），`tests=227`（195 项 RM4 回归 + 32 项 RV64C 定向用例；T41 `fence.i` 跳过，实际执行 226 项），签名占 `0x1C48` 字节，`link.ld` 把 `.rodata` 抬到 `0x8001C000`。

固件用 `.option norvc` 包住 RM4 195 项回归（保持机器码与 RM4 逐字节一致，便于红测对账），再用 `.option rvc` 写 32 项 C 用例，覆盖全部 31 个 RV64C 助记符 + 保留编码非法陷入，并特意混编 16/32 位指令制造跨 32/64 位边界取指。trap 处理器按 `lhu mepc` 的 `inst[1:0]` 决定同步陷入后 `mepc` 步进 2 还是 4。

## 目录与复跑

- `rtl/rm5_core.sv`：可综合 Verilog-2001 核（`imem_rdata_i` 由 32 位扩到 128 位）。
- `tb/rm5_tb.sv`：绿测 testbench，128 KiB 组合读 SRAM，按 `{pc[63:3],3'b000}` 提供 `{W1,W0}` 128 位取指窗口。
- `tb/rm5_red_tb.sv`：把同一 RM5 固件跑在 `../rm4-a-atomics/rtl/rm4_core.sv` 上，捕获首条 16 位压缩指令 `ILLEGAL cause=2`。
- `firmware/rm5_probe.S`、`firmware/link.ld`：227 项裸机探针。
- `scripts/gen_hex.py`：`firmware.bin` → 64 位字 `firmware.hex`。
- `results/green.log`、`results/red.log`、`results/rtl-signature.hex`、`results/verilator-lint.log`、`results/yosys-synth.log`。

```sh
riscv64-elf-as -march=rv64imac_zicsr -mabi=lp64 -mno-relax -o build/probe.o firmware/rm5_probe.S
riscv64-elf-ld -T firmware/link.ld -o build/firmware.elf build/probe.o
riscv64-elf-objcopy -O binary build/firmware.elf build/firmware.bin
python3 scripts/gen_hex.py firmware build/firmware.bin build/firmware.hex
iverilog -g2001 -o build/rm5_tb.vvp tb/rm5_tb.sv rtl/rm5_core.sv
vvp build/rm5_tb.vvp | tee results/green.log
# 红测对照（RM4 核无 RV64C）
iverilog -g2001 -o build/rm5_red_tb.vvp tb/rm5_red_tb.sv ../rm4-a-atomics/rtl/rm4_core.sv
vvp build/rm5_red_tb.vvp | tee results/red.log
verilator --lint-only --Wall --top-module rm5_core rtl/rm5_core.sv | tee results/verilator-lint.log
yosys -p "read_verilog -defer rtl/rm5_core.sv; hierarchy -check -top rm5_core; proc; opt; check -assert; stat" | tee results/yosys-synth.log
```

## 实测结果

- **绿测（RM5 核）**：`SIGNATURE_SUMMARY tests=227 passes=226 fails=0`，`INSTRET 4291 CYCLES 4320 TRAP_EVENTS 10`，`RM5_EXIT_CODE 66`，magic `0x524d355350524f42`、`done=0x444f4e45`。`CYCLES − INSTRET = 29 = −1 + 2×10 + 10`，多拍计数等式在变长取指下保持成立。实测指令混合统计：80 条 16 位指令（41 条落在奇半字 `pc%4=2`、39 条落在偶半字）、4200 条 32 位指令，其中 92 条 32 位取指跨越 32 位边界（`pc[2:1]=1`）、89 条跨越 64 位边界（`pc[2:1]=3`）。
- **红测（RM4 核跑同一 RM5 固件）**：194/194 项 RM4 回归全过，走到首条 16 位压缩指令 `pc=0x0000000080003e68 inst16=0x0001 (c.nop)` 立即 `ILLEGAL cause=2`，`INSTRET 3638 CYCLES 3662 TRAP_EVENTS 9`、`RED_EXIT_CODE 2`。
- **多工具**：Icarus Verilog 13.0 `-g2001` 零 "sorry" 告警；Verilator 5.054 `--lint-only --Wall` 零告警；Yosys 0.47 `hierarchy -check` + `proc` + `opt` + `check -assert` 通过（仅寄存器堆展开为寄存器列表的常规提示）。

## 边界与未实现清单

Zifencei（`fence.i` 在 T41 跳过）、S/U 特权级与 `sret`/`mideleg`/`medeleg`/`satp`、Sv39 分页、`sfence.vma`、PMP、`mtvec` vectored 模式、非对齐访存/AMO 硬件支持、HPM 计数器、CLINT/PLIC/UART 与外部中断线、多 hart 与缓存一致性/IPI/NMI、真实时序收敛（组合读 SRAM / 128 位单拍取指假设）、JTAG/调试 CSR 均不在本里程碑范围。RM4 的 aq/rl 与单 hart 保留集口径保持不变；未做真实编译器全程序（如 xv6）启动验证。
