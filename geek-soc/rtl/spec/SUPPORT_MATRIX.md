# geek-soc RTL RM0 支持矩阵（SUPPORT_MATRIX）

> 状态：**RM0 规格冻结稿**（2027-01-02）。所有条目当前均为「规格已定 / 未实现」——本矩阵是 RTL 实现轨 RM1–RM5 的验收基线，逐条打勾发生在实现里程碑，不在本文件阶段伪造完成状态。
> 规格锚：RISC-V Ratified Specifications Library（docs.riscv.org，2027-01-02 核对）——Unprivileged ISA **v20260120**（2026-01）、Privileged ISA **v20260120**（2026-01）、PLIC **v1.0.0**（2023-02）。测试向量库锚：`riscv/riscv-arch-test`（原 riscv-non-isa 迁移），checkpoint tag `ctp-release-dcffc6b-2026-01-01`，框架 RISCOF/ACT，`tests/` 与 `testplans/` 结构按 2026-01 主干核对。
> 范围来源：`private/ops/2026-12-13-geek-soc-qemu-engineering-roadmap.md` RTL 轨 RM0 定义与 2026-12-18 范围确认段（RTL 首版 = RV64IMAC + M/S 特权级、CSR、异常/中断与 Sv39，验收驱动为裸机自检与 xv6 移植）。

## 0. 图例与验收口径

- `[ ]` 规格已定 / 未实现；`[x]` 已实现且通过 RM0 同一裸机测试入口（见 `TEST_INVENTORY.md`）。
- 「xv6 依赖」列说明 xv6-riscv（`xvos` 终态 OS）对该条目的使用位置；「无」表示该条目不直接被 xv6 使用，仅为规范完备性或调试保留。
- 指令计数口径：RV64I 基础 52 条（不含 Zicsr/Zifencei），M 14 条，A（Zaamo+Zalrsc）22 条，C 在不含 F/D 时 32 条助记符，Zicsr 6 条，Zifencei 1 条——**合计 127 条**。
- 本矩阵与站点文章 [RTL 处理器核规格：RV64IMAC 支持矩阵与 RM0 验收](https://geek-doc.cn/soc-qemu/geek-soc-rtl-spec-rv64imac.html) 内容一致；文档侧重教学叙事，本文件是机器可读的勾选清单。

## 1. 扩展级总览

- [ ] RV64I 基础整数子集 v2.1 —— 52 条指令（§2）
- [ ] Zicsr（CSR 访问指令）v2.0 —— 6 条（§2.7）
- [ ] Zifencei（取指 fence）v2.0 —— 1 条（§2.8）
- [ ] M（整数乘除）v2.0 —— 14 条（§3）
- [ ] A（原子操作）v2.1 —— Zaamo 18 条 + Zalrsc 4 条（§4）
- [ ] C（压缩指令）v2.0 —— 32 条助记符（§5）
- [ ] M 机器模式（Privileged v20260120）（§6 CSR、§8 异常、§9 中断）
- [ ] S 管理模式 + Sv39（§6 CSR、§8 异常、§7 Sv39、§9 中断）
- [ ] U 用户模式（基础必需：xv6 用户态进程）；不实现 U-mode CSRs（senvcfg 等）

## 2. RV64I + Zicsr + Zifencei 指令矩阵

### 2.1 寄存器-立即数运算（9 条）

- [ ] `addi` | R-type I | 内核与用户代码最常用 | ACT `tests/rv64i/I`（addi-01）+ RM0 探针 T3
- [ ] `slti` | R-type I | 比较逻辑 | ACT I 套件 + 探针 T4
- [ ] `sltiu` | R-type I | 无符号比较 | ACT I 套件 + 探针 T5
- [ ] `andi` | R-type I | 位掩码 | ACT I 套件 + 探针 T6
- [ ] `ori` | R-type I | 位设置 | ACT I 套件 + 探针 T7
- [ ] `xori` | R-type I | 位翻转 | ACT I 套件 + 探针 T8
- [ ] `slli` | R-type I (shamt) | 移位 | ACT I 套件 + 探针 T9
- [ ] `srli` | R-type I (shamt) | 逻辑右移 | ACT I 套件 + 探针 T10
- [ ] `srai` | R-type I (shamt) | 算术右移 | ACT I 套件 + 探针 T11

### 2.2 64 位字（W）立即数运算（4 条，RV64I 特有）

- [ ] `addiw` | RV64I | 32 位符号扩展运算（指针算术） | ACT I 套件 + 探针 T12
- [ ] `slliw` | RV64I | 同上 | ACT I 套件 + 探针 T13
- [ ] `srliw` | RV64I | 同上 | ACT I 套件 + 探针 T14
- [ ] `sraiw` | RV64I | 同上 | ACT I 套件 + 探针 T15

### 2.3 寄存器-寄存器运算（10 条）

- [ ] `add` | R-type R | 通用算术 | ACT I 套件 + 探针 T16
- [ ] `sub` | R-type R | 同上 | ACT I 套件 + 探针 T17
- [ ] `sll` | R-type R | 移位 | ACT I 套件 + 探针 T18
- [ ] `slt` | R-type R | 有符号比较 | ACT I 套件 + 探针 T19
- [ ] `sltu` | R-type R | 无符号比较（地址比较） | ACT I 套件 + 探针 T20
- [ ] `xor` | R-type R | 位运算 | ACT I 套件 + 探针 T21
- [ ] `srl` | R-type R | 移位 | ACT I 套件 + 探针 T22
- [ ] `sra` | R-type R | 移位 | ACT I 套件 + 探针 T23
- [ ] `or` | R-type R | 位运算 | ACT I 套件 + 探针 T24
- [ ] `and` | R-type R | 位运算 | ACT I 套件 + 探针 T25

### 2.4 W 系寄存器-寄存器运算（5 条，RV64I 特有）

- [ ] `addw` | RV64I | 32 位运算（int 语义） | ACT I 套件 + 探针 T26
- [ ] `subw` | RV64I | 同上 | ACT I 套件 + 探针 T27
- [ ] `sllw` | RV64I | 同上 | ACT I 套件 + 探针 T28
- [ ] `srlw` | RV64I | 同上 | ACT I 套件 + 探针 T29
- [ ] `sraw` | RV64I | 同上 | ACT I 套件 + 探针 T30

### 2.5 PC 相对与跳转（4 条）

- [ ] `lui` | U-type | 高位常量/地址构造 | ACT I 套件 + 探针 T1
- [ ] `auipc` | U-type | PC 相对寻址（`la` 展开基础） | ACT I 套件 + 探针 T2
- [ ] `jal` | J-type | 函数调用 | ACT I 套件 + 探针 T38
- [ ] `jalr` | I-type | 函数返回/间接跳转 | ACT I 套件 + 探针 T39

### 2.6 条件分支与访存（17 条）

- [ ] `beq` | B-type | 条件逻辑 | ACT I 套件 + 探针 T31
- [ ] `bne` | B-type | 循环条件 | ACT I 套件 + 探针 T32
- [ ] `blt` | B-type | 有符号比较 | ACT I 套件 + 探针 T33
- [ ] `bge` | B-type | 有符号比较 | ACT I 套件 + 探针 T34
- [ ] `bltu` | B-type | 无符号比较 | ACT I 套件 + 探针 T35
- [ ] `bgeu` | B-type | 无符号比较 | ACT I 套件 + 探针 T36
- [ ] `lb` | I-type（load） | 字节读取 | ACT I 套件 + 探针 T42
- [ ] `lbu` | I-type（load） | 无符号字节 | ACT I 套件 + 探针 T43
- [ ] `lh` | I-type（load） | 半字读取 | ACT I 套件 + 探针 T44
- [ ] `lhu` | I-type（load） | 无符号半字 | ACT I 套件 + 探针 T45
- [ ] `lw` | I-type（load） | 32 位读取（符号扩展） | ACT I 套件 + 探针 T46
- [ ] `lwu` | RV64I（load） | 32 位零扩展读取 | ACT I 套件 + 探针 T47
- [ ] `ld` | RV64I（load） | 64 位读取 | ACT I 套件 + 探针 T48/T49
- [ ] `sb` | S-type（store） | 字节写入 | ACT I 套件 + 探针 T50
- [ ] `sh` | S-type（store） | 半字写入 | ACT I 套件 + 探针 T51
- [ ] `sw` | S-type（store） | 32 位写入 | ACT I 套件 + 探针 T52
- [ ] `sd` | RV64I（store） | 64 位写入 | ACT I 套件 + 探针 T53

### 2.7 Zicsr（6 条）

- [ ] `csrrw` | system | mstatus/mie/satp 等读写（xv6 内核高频） | ACT `tests/rv64i/Zicsr` + 探针 T61/T64
- [ ] `csrrs` | system | 置位（xv6 开中断 `csrs sstatus`） | ACT Zicsr + 探针 T62/T65
- [ ] `csrrc` | system | 清位（关中断） | ACT Zicsr + 探针 T63/T66
- [ ] `csrrwi` | system | 立即数写 | ACT Zicsr + 探针 T64
- [ ] `csrrsi` | system | 立即数置位 | ACT Zicsr + 探针 T65
- [ ] `csrrci` | system | 立即数清位 | ACT Zicsr + 探针 T66

### 2.8 Zifencei 与 fence（2 条）

- [ ] `fence` | RV64I | 内存序（弱内存模型屏障） | ACT I 套件 + 探针 T40
- [ ] `fence.i` | Zifencei | 自修改代码同步（动态链接/加载器） | ACT `tests/rv64i/Zifencei` + 探针 T41

### 2.9 环境调用与断点（2 条）

- [ ] `ecall` | system | xv6 用户态系统调用入口（委托到 S 态） | 探针 T54/T181/T184 + ACT privilege 套件
- [ ] `ebreak` | system | 断点/调试陷阱 | 探针 T55

> `nop` 为 `addi zero, zero, 0` 伪指令，不计独立条目。

## 3. M 扩展（14 条）

- [ ] `mul` | R-type R | 用户态算术（xv6 用户程序） | ACT `tests/rv64i/M` + 探针 T80
- [ ] `mulh` | R-type R | 64 位乘法高半（长乘） | ACT M + 探针 T81
- [ ] `mulhsu` | R-type R | 混合符号乘法高半 | ACT M + 探针 T82
- [ ] `mulhu` | R-type R | 无符号乘法高半 | ACT M + 探针 T83
- [ ] `div` | R-type R | 有符号除法（含除 0 = -1 规则） | ACT M + 探针 T84–86
- [ ] `divu` | R-type R | 无符号除法（除 0 = 2^64-1） | ACT M + 探针 T87/88
- [ ] `rem` | R-type R | 有符号余数（除 0 = 被除数） | ACT M + 探针 T89–91
- [ ] `remu` | R-type R | 无符号余数 | ACT M + 探针 T92
- [ ] `mulw` | RV64 M | 32 位乘法 | ACT M + 探针 T93
- [ ] `divw` | RV64 M | 32 位有符号除法 | ACT M + 探针 T94/95
- [ ] `divuw` | RV64 M | 32 位无符号除法 | ACT M + 探针 T96
- [ ] `remw` | RV64 M | 32 位有符号余数 | ACT M + 探针 T97/98
- [ ] `remuw` | RV64 M | 32 位无符号余数 | ACT M + 探针 T99
- [ ] 除 0 与溢出特殊值规则 | — | M spec：div/除 0 → -1、rem → 被除数、溢出值固定 | ACT M 套件覆盖 + 探针 T86/88/91/95/98

## 4. A 扩展（Zaamo 18 + Zalrsc 4）

xv6 依赖：`lr/sc` 支撑自旋锁（spinlock）与无锁队列；AMO 支撑 futex 类原语与内核计数。

- [ ] `amoswap.w` | Zaamo | 32 位交换 | ACT `tests/rv64i/Zaamo` + 探针 T100
- [ ] `amoadd.w` | Zaamo | 原子加 | ACT Zaamo + 探针 T101
- [ ] `amoxor.w` | Zaamo | 原子异或 | ACT Zaamo + 探针 T102
- [ ] `amoand.w` | Zaamo | 原子与 | ACT Zaamo + 探针 T103
- [ ] `amoor.w` | Zaamo | 原子或 | ACT Zaamo + 探针 T104
- [ ] `amomin.w` | Zaamo | 原子最小（有符号） | ACT Zaamo + 探针 T105
- [ ] `amomax.w` | Zaamo | 原子最大（有符号） | ACT Zaamo + 探针 T106
- [ ] `amominu.w` | Zaamo | 原子最小（无符号） | ACT Zaamo + 探针 T107
- [ ] `amomaxu.w` | Zaamo | 原子最大（无符号） | ACT Zaamo + 探针 T108
- [ ] `amoswap.d` | Zaamo | 64 位交换 | ACT Zaamo + 探针 T109
- [ ] `amoadd.d` | Zaamo | 64 位原子加 | ACT Zaamo + 探针 T110
- [ ] `amoxor.d` | Zaamo | 64 位原子异或 | ACT Zaamo + 探针 T111
- [ ] `amoand.d` | Zaamo | 64 位原子与 | ACT Zaamo + 探针 T112
- [ ] `amoor.d` | Zaamo | 64 位原子或 | ACT Zaamo + 探针 T113
- [ ] `amomin.d` | Zaamo | 64 位原子最小 | ACT Zaamo + 探针 T114
- [ ] `amomax.d` | Zaamo | 64 位原子最大 | ACT Zaamo + 探针 T115
- [ ] `amominu.d` | Zaamo | 64 位原子最小（无符号） | ACT Zaamo + 探针 T116
- [ ] `amomaxu.d` | Zaamo | 64 位原子最大（无符号） | ACT Zaamo + 探针 T117
- [ ] `lr.w` / `sc.w` | Zalrsc | 自旋锁保留-条件写链 | ACT `tests/rv64i/Zalrsc` + 探针 T118/T120
- [ ] `lr.d` / `sc.d` | Zalrsc | 64 位保留-条件写 | ACT Zalrsc + 探针 T119
- [ ] aq/rl 顺序位 | A v2.1 | 内核同步原语顺序语义 | RM2 定向向量（单 hart 功能级）
- [ ] 保留集干扰行为 | A v2.1 | sc 失败重试循环 | RM2 定向向量（含他 hart 干扰用例为二期，单 hart 同 hart 重试已覆盖）

## 5. C 扩展（RV64C，不含 F/D 变体，32 条助记符）

xv6 依赖：内核与用户镜像全部以 RVC 编译，.text 约 25–30% 为压缩指令；压缩指令相关的 trap 语义（mepc[1]、2 字节步进）是 xv6 trap 路径的真实约束。

- [ ] `c.addi` | Q1 | 高频自增 | ACT `tests/rv64i/Zca` + 探针 T140
- [ ] `c.addi4spn` | Q0 | 栈帧偏移 | ACT Zca + 探针 T141
- [ ] `c.addi16sp` | Q1 | 栈指针调整 | ACT Zca + 探针 T142
- [ ] `c.lui` | Q1 | 高位常量 | ACT Zca + 探针 T143
- [ ] `c.li` | Q1 | 立即数装载 | ACT Zca + 探针 T144
- [ ] `c.mv` | Q2 | 寄存器搬移 | ACT Zca + 探针 T145
- [ ] `c.slli` | Q1/Q2 | 移位（RV64 6 位 shamt） | ACT Zca + 探针 T146
- [ ] `c.ld` | Q0 | 64 位压缩加载 | ACT Zca + 探针 T147
- [ ] `c.sd` | Q0 | 64 位压缩存储 | ACT Zca + 探针 T147
- [ ] `c.lw` | Q0 | 32 位压缩加载 | ACT Zca + 探针 T148
- [ ] `c.sw` | Q0 | 32 位压缩存储 | ACT Zca + 探针 T148
- [ ] `c.ldsp` | Q2 | 栈上 64 位加载 | ACT Zca + 探针 T149
- [ ] `c.sdsp` | Q2 | 栈上 64 位存储 | ACT Zca + 探针 T149
- [ ] `c.lwsp` | Q2 | 栈上 32 位加载 | ACT Zca + RM2 定向
- [ ] `c.swsp` | Q2 | 栈上 32 位存储 | ACT Zca + RM2 定向
- [ ] `c.andi` | Q1 | 位运算 | ACT Zca + 探针 T151
- [ ] `c.srli` | Q1 | 逻辑右移 | ACT Zca + 探针 T152
- [ ] `c.srai` | Q1 | 算术右移 | ACT Zca + 探针 T153
- [ ] `c.and` | Q1 | 位运算 | ACT Zca + 探针 T154
- [ ] `c.or` | Q1 | 位运算 | ACT Zca + 探针 T155
- [ ] `c.xor` | Q1 | 位运算 | ACT Zca + 探针 T156
- [ ] `c.sub` | Q1 | 减法 | ACT Zca + 探针 T157
- [ ] `c.add` | Q2 | 加法 | ACT Zca + 探针 T158
- [ ] `c.addiw` | Q2 | 32 位立即数加（RV64 专属） | ACT Zca + 探针 T159
- [ ] `c.addw` | Q1 | 32 位加法（RV64 专属） | ACT Zca + 探针 T160
- [ ] `c.subw` | Q1 | 32 位减法（RV64 专属） | ACT Zca + 探针 T161
- [ ] `c.beqz` | Q1 | 条件分支 | ACT Zca + 探针 T162
- [ ] `c.bnez` | Q1 | 条件分支 | ACT Zca + 探针 T163
- [ ] `c.j` | Q1 | 无条件跳转 | ACT Zca + 探针 T164
- [ ] `c.jr` | Q2 | 间接跳转/返回 | ACT Zca + 探针 T165
- [ ] `c.jalr` | Q2 | 间接调用（RV64：`c.jal` 不存在） | ACT Zca + 探针 T166
- [ ] `c.nop` / `c.ebreak` | Q1/Q2 | 填充与断点 | ACT Zca + 探针 T58/T167
- [ ] 2 字节对齐非法压缩指令 → illegal instruction、mepc[1]=1 | trap 语义 | xv6 trap 路径 PC 对齐规则 | 探针 T57 + ACT privilege
- [ ] `c.flw/c.fsw/c.fld/c.fsd/c.flwsp/c.fswsp/c.fldsp/c.fsdsp` | **不实现**（依赖 F/D） | xv6 无依赖（RISCV=没有 F/D 的 rv64imac 编译） | 不适用

## 6. CSR 矩阵

约定：M 模式全套按 Privileged v20260120 的「必须/可选」分类实现；可选类仅当 xv6 或 OpenSBI（RM3）需要时进入矩阵。计数器只实现 Zicntr 基础（cycle/instret/time），HPM 计数器可选基座保留地址。

### 6.1 M 模式——标识（5）

- [ ] `mvendorid` | 只读 | 平台识别 | ACT Zicsr/privilege + 定向
- [ ] `marchid` | 只读 | 核心架构 ID（geek-soc 登记） | 定向
- [ ] `mimpid` | 只读 | 实现版本 | 定向
- [ ] `mhartid` | 只读 | hart 编号（xv6 `cpuid()` 依赖） | 探针 T60
- [ ] `mconfigptr` | 只读（可选） | 配置块指针；首版置 0 | 定向

### 6.2 M 模式——trap 与状态（12）

- [ ] `mstatus`（含 MIE/MPIE/MPP/FS 清零语义） | 读写 | trap 进入/返回、中断全局开关 | 探针 T170/T171/T187。**坑位备忘**：SXL 在 bits 35:34（`2<<34`），MPRV 在 bit 17（`0x20000`）——探针曾把 0x20000 当 SXL 写入，导致 MPRV=1 + MPP=S 时 M 态访存按 S 权限走 PMP 检查，在 PMP grant 配置前全部 access fault；进 S 态入口处必须显式清 MPRV。QEMU TCG 对 SXL/UXL 不做 WARL 自动补位
- [ ] `misa`（I/M/A/C/S 位） | 读写 | ISA 能力声明 | 探针 T67
- [ ] `medeleg` | 读写 | U-ecall/页故障等委托（xv6 依赖 U-ecall 委托到 S） | 探针 T184
- [ ] `mideleg` | 读写 | S 级定时器/软件/外部中断委托（xv6 时钟依赖） | 探针 T188
- [ ] `mie`（MTIE/MSIE/MEIE/STIE/SSIE/SEIE） | 读写 | 中断使能 | 探针 T170/T171
- [ ] `mtvec`（direct 模式；vectored 不实现） | 读写 | M trap 入口 | 探针 T54–58
- [ ] `mcounteren` | 读写 | 计数器访问委托（S 态读 cycle/instret） | RM3 定向
- [ ] `mscratch` | 读写 | trap 上下文暂存 | 探针 T61–66
- [ ] `mepc` | 读写 | trap 返回 PC（含压缩 2 字节语义） | 探针 T56/57
- [ ] `mcause` | 读写 | trap 原因 | 全部 trap 测试
- [ ] `mtval` | 读写 | 故障地址/指令 | 探针 T181
- [ ] `mip`（MTIP/MSIP/SEIP/SSIP 视图） | 读写 | 中断挂起状态 | 探针 T170/T171

### 6.3 M 模式——环境与安全（2）

- [ ] `menvcfg` | 读写 | S 态环境配置（Svadu ADE 位走此寄存器） | RM3 定向
- [ ] `mseccfg` / PMP（pmpcfg0–15、pmpaddr0–63） | **不实现完整 PMP** | xv6 不依赖；但**一条 NAPOT 全域 grant（pmpaddr0=0x0FFFFFFFFFFFFFFF，pmpcfg0=R|W|X|NAPOT、L=0）必须实现**——没有 PMP 规则时 M 态无法合法降到 S/U 态（QEMU 会对无 grant 的 mret/mode-drop 报 access fault；真实硬件同规）。探针在进 S 态前编程该规则；注意先写 pmpaddr 再写 pmpcfg（cfg 一旦带 L 位，pmpaddr 写入被锁忽略）。M 态代写 mtimecmp（SBI set_timer 路径）同样依赖此 grant | 探针 Sv39 入口段

### 6.4 M 模式计数器（4 组）

- [ ] `mcycle` / `cycle` | 读写/只读 | 时间片统计 | RM2 定向
- [ ] `minstret` / `instret` | 读写/只读 | 指令计数 | RM2 定向
- [ ] `mhpmcounter3–31` / `mhpmevent3–31` | 读写（可选） | HPM 基座：地址空间保留、复位为 0 | 不阻塞 xv6
- [ ] `mcountinhibit` | 读写 | 计数器抑制 | RM2 定向
- [ ] `time` | 只读（mtime 映射） | xv6 旧口径读时间；CLINT mtime 为主 | RM2 定向

### 6.5 S 模式（11）

- [ ] `sstatus`（SIE/SPIE/SPP/UM） | 读写 | xv6 内核开/关中断、trap 返回模式 | 探针 T184–188
- [ ] `sie` | 读写 | S 中断使能 | 探针 T188
- [ ] `stvec`（direct） | 读写 | S trap 入口（xv6 kernelvec） | 探针 T181–184
- [ ] `scounteren` | 读写 | 用户态计数器使能 | RM3 定向
- [ ] `sscratch` | 读写 | xv6 trampoline 交换核（用户/内核切换关键） | RM3 定向
- [ ] `sepc` | 读写 | S trap 返回 PC | 探针 S handler
- [ ] `scause` | 读写 | S trap 原因 | 探针 T184
- [ ] `stval` | 读写 | 页故障地址（xv6 缺页处理依赖） | 探针 T181
- [ ] `sip` | 读写 | S 中断挂起 | RM2 定向
- [ ] `satp`（MODE=8 Sv39） | 读写 | 页表基址（xv6 w_satp） | 探针 T180–183
- [ ] `senvcfg` | 读写（可选） | U 态环境配置；首版复位 0 | 不阻塞 xv6
- [ ] `stimecmp`（Sstc） | **不实现** | xv6 通过 SBI set_timer 走 mtimecmp，不依赖 Sstc | 已知不支持项

## 7. Sv39 支持口径

- [ ] 页级：4 KiB / 2 MiB（超级页）/ 1 GiB（超级页）三级页表 | xv6 只用 4K，但 2M/1G 为规范完备项 | ACT `tests/priv/Sv` + 探针 T180
- [ ] PTE 标志：V/R/W/X/U/G/A/D 全位实现 | xv6 walk() 构造 V|R|W|X|U±G | ACT Sv + 探针 T180。**位值口径（探针实测锚定）**：V=1 R=2 W=4 X=8 U=0x10 A=0x20 D=0x40 G=0x80；探针叶子用 `0x6F`（无 U——S 态执行 U 页且 SUM=0 会页故障）、数据窗 `0x67`；**非叶子 PTE 只允许 V=1**（bits 9-10 为 RSW，写 0x201 会被 QEMU 判 reserved bits 走 TRANSLATE_FAIL）。探针页表占 9 页：`0x80020000`–`0x80028FFF`（root + 三个窗口各自的 L1 + 叶子表）
- [ ] A/D 位更新策略：**Svadu（硬件置位）**，`menvcfg.ADE` 复位为 1；Svade 软件维护模式不实现 | xv6 不写 A/D 位，依赖硬件置位（与 QEMU virt 默认行为对齐） | 探针 T187 + ACT `tests/priv/Svadu`
- [ ] `satp.MODE=8`、ASID 16 位、PPN 44 位 | satp 写入与 sfence.vma ASID 参数 | 探针 T180
- [ ] `sfence.vma`（全量/带 rs1/带 rs1+rs2/ASID 参数） | xv6 内核换页表后刷新 TLB | 探针 T183 + ACT Sv
- [ ] 权限违例 → S 级页故障（fetch/load/store 三类） | xv6 usertrap 缺页路径 | ACT `tests/priv/ExceptionsSv` + 探针 T181
- [ ] Svnapot / Svpbmt / Svinval | **不实现** | xv6 无依赖 | 已知不支持项
- [ ] TLB：单 hart 无一致性要求；sfence.vma 必须全量冲刷（M/S 两级均需） | 正确性硬约束 | 探针 T183

## 8. 异常清单（mcause 同步类）

- [ ] mcause 0 | Instruction address misaligned | xv6 不依赖（编译器保证对齐） | 探针（RM2 定向构造跳转）+ ACT privilege
- [ ] 1 | Instruction access fault | —（MMIO 取指保护语义） | ACT privilege + 定向
- [ ] 2 | Illegal instruction | xv6 panic 路径；U 态访问特权 CSR 属此类 | 探针 T56/T57/T186
- [ ] 3 | Breakpoint | 调试 | 探针 T55/T58
- [ ] 4 | Load address misaligned | **首版不实现对齐支持**：非对齐访存一律触发本异常（见已知不支持项） | ACT `tests/rv64i/Misalign` 系列为豁免套件（QEMU 允许非对齐，RTL 不允许——对照时以 RTL 行为为准记录差异）
- [ ] 5 | Load access fault | — | 探针 T0（UART 探测）+ ACT privilege
- [ ] 6 | Store/AMO address misaligned | 同 mcause 4 | 同上
- [ ] 7 | Store/AMO access fault | — | ACT privilege
- [ ] 8 | Environment call from U-mode | xv6 系统调用入口（必须委托到 S） | 探针 T184
- [ ] 9 | Environment call from S-mode | OpenSBI/SBI 调用（RM3） | 探针 T54（M 态 ecall=11 另测）
- [ ] 11 | Environment call from M-mode | 裸机自检 | 探针 T54
- [ ] 12 | Instruction page fault | xv6 内核 COW/懒分配路径 | ACT ExceptionsSv + RM3 定向
- [ ] 13 | Load page fault | xv6 缺页（stval 携带故障 VA） | 探针 T181
- [ ] 15 | Store/AMO page fault | xv6 COW 写缺页 | RM3 定向

## 9. 中断清单（mcause 异步类）

- [ ] mcause 0x8000000000000001 | Supervisor software interrupt（SSIP） | xv6 进程间唤醒（CLINT msip 委托） | RM2 定向（mip.SSIP 写入触发）
- [ ] 0x8000000000000003 | Machine software interrupt（MSIP） | 裸机/自检 | 探针 T171（CLINT msip）
- [ ] mcause 0x8000000000000005 | Supervisor timer interrupt（STIP，经 mideleg） | xv6 时钟 tick（mtimecmp + SBI set_timer） | **QEMU 上不可直接取证**：QEMU ACLINT 的 mtimecmp 只抛 MTIP（bit 7），bit 5 不可委托；探针 T188 以 S 态直写 `sip.SSIP` 注入委托软件中断（scause 0x8000000000000001）验证同一条 mideleg/sret 链路。STIP 真实路径归 RTL（RM3）或 SBI set_timer（M 态代写 mtimecmp）实现 |
- [ ] 0x8000000000000007 | Machine timer interrupt（MTIP） | 裸机自检/调试 | 探针 T170
- [ ] 0x8000000000000009 | Supervisor external interrupt（SEIP，经 PLIC） | xv6 UART/virtio 中断 | RM2/RM4 定向（PLIC claim/complete）
- [ ] 0x800000000000000B | Machine external interrupt（MEIP） | PLIC 上下文 | RM2/RM4 定向
- [ ] 中断优先级与嵌套语义（M > S > U；同 hart 不抢占同/低级） | spec 行为 | xv6 依赖全局开关而非嵌套 | RM2 定向

## 10. 已知不支持项（RM0 边界外，逐项标注 xv6 依赖）

| 不支持项 | 说明 | xv6 是否依赖 |
|---|---|---|
| F/D 单双精度浮点 | 无 FPU 寄存器堆与 mstatus.FS；misa 不含 F/D 位 | **否**（xv6-riscv 内核与用户程序按 rv64imac/lp64 编译，soft-float） |
| V 向量扩展 | 不实现 | 否 |
| H 虚拟化扩展 | 不实现 | 否 |
| Sstc（stimecmp/stimecmph） | 不实现，S 态定时器走 CLINT mtimecmp + SBI | 否（xv6 用 SBI set_timer） |
| Svade（A/D 软件维护） | 只实现 Svadu 硬件置位 | 否（xv6 不写 A/D） |
| Svnapot / Svpbmt / Svinval | 不实现 | 否 |
| PMP（mseccfg/pmpcfg/pmpaddr） | 不实现 | 否（无安全边界需求） |
| 非对齐访存硬件支持 | 一律 trap（misaligned exception）；不提供 M 态软件模拟 | 否（xv6 以对齐方式访问；QEMU 允许非对齐属环境差异，对照时记录） |
| mtvec vectored 模式 | 只实现 direct 模式 | 否（xv6 用 direct） |
| HPM 计数器 3–31 功能 | 地址保留、恒 0 | 否 |
| U-mode CSRs（senvcfg 之外：uie/uip/utvec 等） | U 态存在但无 U 态 trap/中断 | 否 |
| Debug（dcsr/dpc/dscratch，Sdext） | 不实现；调试走 gdbstub 之外的仿真器路径 | 否 |
| 双核 SMP/IPI | 单 hart 首版；mhartid 恒 0 | 二期储备（roadmap v1.x） |
| Zicntr 之外的 Zihpm/Zihintpause/Zawrs/Zacas/Zabha/Zicond 等 | 不实现 | 否 |
| Zmmul | 不适用（直接实现完整 M） | — |

## 11. 修订记录

- 2027-01-02：RM0 首版冻结。127 条指令 + 33 组 CSR 行 + 13 类异常 + 6 类中断 + 15 项已知不支持。规格锚 v20260120 / v20260120 / PLIC v1.0.0。
