# RM4 · RV64A 原子指令扩展（RV64IM + Zicsr/trap + RV64A）

配套站点文章：`/soc-qemu/geek-soc-rtl-rm4-atomics.md`（geek-doc.cn，RTL 处理器轨第四次实现）。

在 RM3（RV64IM + 最小 Zicsr/M 模式 trap/mret，三态状态机）基础上补齐 **RV64A（Atomic，原子指令扩展）22 条指令**：`lr.w`/`sc.w`/`lr.d`/`sc.d` 与 `.w`/`.d` 两组共 18 条 AMO。端口契约、签名块 `0x80010000`、finisher `0x00100000` / `0x00425555 → exit 66` 全部继承 RM3；不实现 C、Zifencei、S/U 特权级、Sv39、PMP、CLINT/PLIC/UART（留 RM5+）。

## 指令表与编码

所有 A 扩展指令共用 opcode `7'b0101111`，`funct3=3'b010` 表示 32 位字（`.w`），`funct3=3'b011` 表示 64 位双字（`.d`）；`funct5=inst[31:27]`，`aq=inst[26]`、`rl=inst[25]`，`rs2=inst[24:20]`，`rs1=inst[19:15]` 给出有效地址（无立即数偏移）。

| funct5 | `.w`（funct3=010） | `.d`（funct3=011） | rd 得到的旧值/返回值 |
|---|---|---|---|
| `00000` | `amoadd.w` | `amoadd.d` | 内存旧值（`.w` 符号扩展） |
| `00001` | `amoswap.w` | `amoswap.d` | 内存旧值（`.w` 符号扩展） |
| `00010` | `lr.w`（rs2 必须 0） | `lr.d`（rs2 必须 0） | 内存旧值（`.w` 符号扩展） |
| `00011` | `sc.w` | `sc.d` | 成功 0 / 失败 1 |
| `00100` | `amoxor.w` | `amoxor.d` | 内存旧值（`.w` 符号扩展） |
| `01000` | `amoor.w` | `amoor.d` | 内存旧值（`.w` 符号扩展） |
| `01100` | `amoand.w` | `amoand.d` | 内存旧值（`.w` 符号扩展） |
| `10000` | `amomin.w`（有符号） | `amomin.d`（有符号） | 内存旧值（`.w` 符号扩展） |
| `10100` | `amomax.w`（有符号） | `amomax.d`（有符号） | 内存旧值（`.w` 符号扩展） |
| `11000` | `amominu.w`（无符号） | `amominu.d`（无符号） | 内存旧值（`.w` 符号扩展） |
| `11100` | `amomaxu.w`（无符号） | `amomaxu.d`（无符号） | 内存旧值（`.w` 符号扩展） |

非法编码一律触发 `mcause=2`、`mtval` 记录指令字：`funct3` 非 010/011、`funct5` 不在上表、`lr` 的 `rs2 != 0`。`.w`/`.d` 自然对齐检查（`addr[1:0]=0` / `addr[2:0]=0`）失败触发 `mcause=6`、`mtval` 记录故障地址。

## 旧值语义与 `.w` 宽度规则

AMO 在一个 `ST_FETCH` 周期内对组合读 SRAM 完成读-改-写：组合读 `dmem_rdata_i` 取旧值，按 `funct5` 算出新值，同拍经 `dmem_be_o`/`dmem_wdata_o` 写回内存，同时把**旧值**写回 `rd`（这是最容易写反的一条）。`.w` 操作只改写低 32 位（高 32 位字节使能关闭、内存高位保持不变），忽略 `rs2` 高 32 位，并把 32 位旧值**符号扩展**到 64 位写入 `rd`；`.d` 操作 64 位全宽。`min`/`max` 与 `minu`/`maxu` 分别按有符号与无符号比较。

## 保留集（reservation）规则

RTL 中新增三个状态寄存器：`res_valid_q`（有效位）、`res_addr_q[63:0]`（保留地址）、`res_is_d_q`（保留宽度，`.w`=0 / `.d`=1）。

- `lr.w`/`lr.d`：置位 reservation，记录当前地址与宽度，并把读回的旧值写入 `rd`；新的 `lr` 覆盖旧 reservation。
- `sc.w`/`sc.d`：仅当 `res_valid_q==1 && res_addr_q==mem_addr && res_is_d_q==funct3[0]` 时成功——写回 `rs2`（`.w` 只写低 32 位）并写 `rd=0`；否则不写内存、`rd=1`。失败码固定 1（规范允许任意非零值）。
- **无论成功或失败，`sc` 都消费掉 reservation**（`res_valid_q <= 0`）。
- 本单 hart 简化边界下，以下事件也清空 reservation：任意其它普通 `store`、任意 AMO（含失败的 `sc` 之外的全部 AMO）、任意同步陷入（cause 2/3/4/6/11）或中断。这是保守而合法的实现：可能带来虚假失败，但不会漏清，且不伪造多核缓存一致性或保留集监听（snoop）。

## aq/rl 简化口径

`aq`（acquire，获取序）与 `rl`（release，释放序）共 4 种组合全部译码为合法指令；在本核的单 hart、按序、组合读 SRAM 模型里，每条指令一拍提交，没有写缓冲、乱序发射或私有缓存，因此这 4 种组合的可见效果等价于按序执行，不额外生成 barriers 或缓存一致性事务。真实多 hart 的 release consistency、LR/SC 约束循环（16 条指令 / 64 字节）与缓存一致性留待多核 SoC 阶段。

## 寄存器 / 存储端口改动

对外端口与 `rm3_core` **完全一致**（`imem_*`、`dmem_*`、`pc_o`、`illegal_o`、`illegal_pc_o`、`trap_cause_o`、`instret_o`、`mcause_o`、`trap_event_o`），便于直接替换做红绿对账。内部改动：

- `mem_addr`：AMO/LR/SC 使用 `rs1_val`（R 型无立即数），load/store 保持 `rs1_val + imm_i/imm_s`；
- `dmem_wdata_o` / `dmem_be_o`：AMO 与成功 `sc` 与 `op_store` 共用写端口，AMO 的 `amo_be` 为 `.w` 时 `8'h0F << byte_off`、`.d` 时 `8'hFF`；
- `wb_data` / `wb_rf`：纳入 `op_amo`，LR/AMO 写旧值、SC 写 0/1；
- `trap_cause` / `trap_mtval`：新增 `amo_misalign → cause 6`，`bad_amo → cause 2`；
- `res_valid_q`/`res_addr_q`/`res_is_d_q`：陷入/中断与正常提交分支更新。

Testbench 的 SRAM 写提交改为 **posedge 非阻塞赋值（用时钟沿前的 `dmem_be`/`dmem_wdata`）**：RM3 TB 在 `#1` 用时钟沿后的组合信号写内存，会把 AMO 的新值提前一拍落到内存，导致 AMO 的 `rd` 读回新值而非旧值。这一改动是单拍读-改-写正确性的关键（见 `tb/rm4_tb.sv` 注释）。

## 签名 ABI

完整继承 RM0–RM3：签名块 `0x80010000`，头 5 字 `[magic][tests][passes][fails][done]`，`+40 + 32*id` 为每项 `[id][pass][got][exp]`，每项 4 个 64 位小端字；finisher `0x00100000` 写 `0x00425555 → exit 66`，任一 FAIL 写 `0x00015555 → exit 1`。magic 升版为 `0x524D345350524F42`（`"RM4SPROB"`），`tests=195`（79 项 RV64IM 回归 + 49 项 RM3 Zicsr/trap 回归 + 66 项 RV64A 定向用例；跳过 T41 `fence.i`，实际执行 194 项）。195 项签名占 `0x1868` 字节，链接脚本把 `.rodata` 抬到 `0x8001C000`。

## 目录与复跑

- `rtl/rm4_core.sv`：可综合 Verilog-2001 核（端口契约与 RM3 一致）。
- `tb/rm4_tb.sv`：绿测 testbench，128 KiB 小端组合读 SRAM、记录 `TRAP_EVENT`、转储签名块、截获 finisher。
- `tb/rm4_red_tb.sv`：把同一 RM4 固件跑在 `../rm3-csr-trap/rtl/rm3_core.sv` 上，捕获首条 RV64A 指令的 `ILLEGAL cause=2`。
- `firmware/rm4_probe.S`、`firmware/link.ld`：195 项定向探针，T1–T129 与 RM3 逐 ID 同值，T130–T195 覆盖 18 条 AMO `.w`/`.d` 旧值与新值、有符号/无符号 min/max、LR/SC 成功与失败（消费、地址不匹配、其它 store / AMO 清保留集、宽度不匹配）、`.w` 符号扩展与 `aq`/`rl` 编码。
- `scripts/gen_hex.py`：`firmware.bin` → 64 位字 `firmware.hex`。
- `results/green.log`、`results/red.log`、`results/rtl-signature.hex`、`results/verilator-lint.log`、`results/yosys-synth.log`。

```sh
riscv64-elf-as -march=rv64ima_zicsr -mabi=lp64 -mno-relax -o build/probe.o firmware/rm4_probe.S
riscv64-elf-ld -T firmware/link.ld -o build/firmware.elf build/probe.o
riscv64-elf-objcopy -O binary build/firmware.elf build/firmware.bin
python3 scripts/gen_hex.py firmware build/firmware.bin build/firmware.hex
iverilog -g2001 -o build/rm4_tb.vvp tb/rm4_tb.sv rtl/rm4_core.sv
vvp build/rm4_tb.vvp | tee results/green.log
# 红测对照（RM3 核无 RV64A）
iverilog -g2001 -o build/rm4_red_tb.vvp tb/rm4_red_tb.sv ../rm3-csr-trap/rtl/rm3_core.sv
vvp build/rm4_red_tb.vvp | tee results/red.log
verilator --lint-only --Wall --top-module rm4_core rtl/rm4_core.sv | tee results/verilator-lint.log
yosys -p "read_verilog -defer rtl/rm4_core.sv; hierarchy -check -top rm4_core; proc; opt; check -assert; stat" | tee results/yosys-synth.log
```

## 实测结果

- **绿测（RM4 核）**：`SIGNATURE_SUMMARY tests=195 passes=194 fails=0`，`INSTRET 3632 CYCLES 3655 TRAP_EVENTS 8`，`RM4_EXIT_CODE 66`，magic `0x524d345350524f42`、`done=0x444f4e45`。8 次陷入与 RM3 的 PC 和 cause 逐条相同，`CYCLES − INSTRET = 23 = −1 + 2×8 + 8` 回归等式保持成立。
- **红测（RM3 核跑同一 RM4 固件）**：RM3 129 项签名用例 128/128 全过，走到首条 A 指令 `pc=0x0000000080002790 inst=0x0872a9af (amoswap.w)` 立即 `ILLEGAL cause=2`，`INSTRET 2346 CYCLES 2370`、`RED_EXIT_CODE 2`。
- **多工具**：Icarus Verilog 13.0 `-g2001` 零 "sorry" 告警；Verilator 5.054 `--lint-only --Wall` 零告警；Yosys 0.47 `hierarchy -check` + `proc` + `opt` + `check -assert` 通过（仅寄存器堆展开为寄存器列表的常规提示）。

## 边界与未实现清单

C（压缩）、Zifencei、S/U 特权级与 `sret`/`mideleg`/`medeleg`/`satp`、Sv39 分页、`mtvec` vectored 模式、PMP、非对齐访存/AMO 硬件支持、HPM 计数器、CLINT/PLIC/UART 与外部中断线、多 hart 与缓存一致性/IPI/NMI、真实时序收敛（组合读 SRAM 假设）、JTAG/调试 CSR 均不在本里程碑范围。`aq`/`rl` 仅按单 hart 按序约束处理，不提供多核存储序或 LR/SC 事件性保证。
