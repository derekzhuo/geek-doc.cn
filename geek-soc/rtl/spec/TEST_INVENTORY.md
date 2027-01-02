# geek-soc RTL RM0 测试清单（TEST_INVENTORY）

> 状态：RM0 规格冻结稿（2027-01-02）。本文件回答两个问题：每条指令/异常/中断的测试向量从哪里来（来源 A：riscv-arch-test 官方套件；来源 B：自写定向向量），以及同一份裸机测试镜像怎么在三个 golden 目标（QEMU `virt` / 自定义 `geek_soc64` / RTL 仿真）上跑同一份通过清单。
> 配套文件：[`SUPPORT_MATRIX.md`](SUPPORT_MATRIX.md)（逐条支持矩阵）、[`MEMORY_MAP.md`](MEMORY_MAP.md)（RTL SoC 内存映射提案）。站点文章：`soc-qemu/geek-soc-rtl-spec-rv64imac.md`。

## 1. 向量来源 A：riscv-arch-test（ACT）

- 仓库：`riscv/riscv-arch-test`（GitHub；原 `riscv-non-isa` 组织已迁移）。锚定 checkpoint tag **`ctp-release-dcffc6b-2026-01-01`**（2027-01-02 经 GitHub API 核对为最新 checkpoint 之一），框架为 ACT/RISCOF 世代，目录结构 `tests/`（用例）+ `testplans/`（覆盖计划 CSV）。
- RV64 相关套件路径与对应矩阵条目：

| 矩阵节 | 套件路径 | 说明 |
|---|---|---|
| §2 RV64I | `tests/rv64i/I/` | 基础整数指令逐条 `*'-01.S'` |
| §2.7 Zicsr | `tests/rv64i/Zicsr/` | CSR 指令行为 |
| §2.8 Zifencei | `tests/rv64i/Zifencei/` | fence.i |
| §2.9/§8 | `tests/rv64i/Misalign/`（豁免） | 非对齐套件：RTL 首版非对齐必 trap，见 §5 差异口径 |
| §3 M | `tests/rv64i/M/` 与 `tests/rv64i/Zmmul/`（后者不用） | 乘除含除 0/溢出规则 |
| §4 A | `tests/rv64i/Zaamo/`、`tests/rv64i/Zalrsc/` | AMO 与 lr/sc |
| §5 C | `tests/rv64i/Zca/`、`tests/rv64i/Zcb/`（Zcb 不用） | 压缩指令；F/D 变体套件不用 |
| §2.9 环境类 | `tests/rv64i/Zicntr/`、`tests/rv64i/Zihpm/`（HPM 不用） | 计数器 |
| §6/§8 特权 | `tests/priv/priv/`、`tests/priv/ExceptionsSv/`、`tests/priv/Sv/`、`tests/priv/Svade/`、`tests/priv/Svadu/`、`tests/priv/Svbare/` | trap 语义与 Sv39 变体；PMP 系套件不用 |
| 计划 | `testplans/I.csv`、`M.csv`、`Zaamo.csv`、`Zalrsc.csv`、`Zca.csv`、`Zicsr.csv`、`Zicntr.csv`、`Zifencei.csv`、`priv/` | 覆盖范围核对 |

- 运行框架：RISCOF，DUT 侧需提供 `riscv-config` YAML（RTL 侧在 RM2 接入 ACT 时编写；RM0 阶段先以自写探针 + QEMU 对照落地，ACT 全量回归排 RM1–RM3）。
- 已知免责（上游 README 声明，照抄口径）：misalign 系列在「非对齐访问行为可变」的目标上必然签名不匹配；privilege 套件要求目标在 `RVMODEL_BOOT` 前把 `mtvec` 指到可写可读内存且 M 态 `mtvec` 完全可写——RTL testbench 必须满足这两条，否则整套 privilege 套件按上游口径直接豁免。

## 2. 向量来源 B：自写定向向量（RM0 探针）

探针：[`geek-soc/rtl/rm0-probe/`](../rm0-probe/)（单文件 RV64 汇编 `firmware/probe.S`，GNU as `-march=rv64imac_zicsr_zifencei`，链接脚本 VMA=LMA=0x80000000）。它同时是三处 golden 的「同一裸机测试入口」。

覆盖场景（ACT 覆盖不到或需要真实机器行为的部分）：

| 探针测试 ID 组 | 场景 | 为什么需要定向向量 |
|---|---|---|
| T1–T53 | RV64I 全基础指令含 W 系 | 与 ACT 交叉印证；单文件可跑 |
| T54–T58 | ecall/ebreak/illegal-32bit/illegal-compressed/c.ebreak | 验证 mepc 步进规则：压缩 PC 位 `mepc[1]=1`、返回步进 2 字节——ACT privilege 套件不专门覆盖。**注意**：4 字节指令落在 2 mod 4 地址时该启发式会错步 +2，故探针中所有故意 fault 的非压缩指令一律 `.p2align 2` + `norvc` 对齐 |
| T60–T67 | Zicsr 六条 + misa A/C/I/M/S 位 | 单镜像自检 |
| T80–T99 | M 乘除 + 除 0/溢出特殊值 | 与 ACT 交叉印证 |
| T100–T120 | A 全 22 条 + 同 hart lr/sc 重试环 | 单 hart 环境下 AMO 功能语义 |
| T140–T167 | C 32 条助记符显式压缩编码 | 保证压缩路径被真实执行而非编译器巧合 |
| T170/T171 | M 定时器中断（CLINT mtimecmp）、M 软件中断（msip） | 平台级（CLINT 地址映射）行为，ACT 不含。**平台差异**：`geek_soc64` 无 CLINT/ACLINT，探针经「mtimecmp 预置 + 轮询 mip.MTIP」自适应探测（geek 对未分配地址 load 静默回 0 但 store access fault，故以 mtimecmp store 是否 fault 判定），无 CLINT 时跳过这两条——virt 全绿 `tests=0x92`（146），geek_soc64 全绿 `tests=0x90`（144），对账按各自平台基数 |
| T180–T183 | Sv39 恒等映射 + VA 别名、缺页 + stval、SFENCE.VMA 冲刷有效性 | TLB 行为必须真实机器验证。S 模式页故障须经 `medeleg` 委托（位 12/13/15），否则上抛 M 态 |
| T184–T186 | U-ecall 委托到 S（xv6 系统调用路径）、U 态特权 CSR → illegal、MPP 记录 | xv6 依赖的核心 trap 链 |
| T187 | A/D 位策略（Svadu 硬件置位） | 环境相关行为 |
| T188 | S 级中断经 `mideleg` 委托 | **实现口径**：QEMU ACLINT 的 mtimecmp 只抛 MTIP（bit 7 不可委托），STIP 委托路径在 QEMU 上不可达；探针改用 S 态直写 `sip.SSIP`（bit 1，经 `mideleg` 路由）注入委托软件中断，验证同一条 sret/委托链路（`scause=0x8000000000000001`）。handler 必须无条件清 `sip.SSIP`，否则 sret 立即重入 |
| UART 探测 | 双候选基址探测：`0x10000000`（virt）/ `0x101000`（geek_soc64），读 LSR 判定 | 同一镜像跨 virt/geek_soc64/RTL；geek_soc64 的 UART 在 MMIO 窗口 `0x101000` |

退出契约：全部通过 → sifive test finisher（`0x100000`）写 `0x00425555`，QEMU 进程退出码 **66**；任一 FAIL → `0x00015555` 退出码 1；意外 trap → `0x00023333` 退出码 2（M）或 `0x00033333` 退出码 3（S）。签名块位于 `0x80010000`：`+0` magic `0x524D305350524F42`、`+8` tests、`+16` passes、`+24` fails、`+32` done 标志（`0x444F4E45`）/意外 trap 标记（`0xDEADBEEF`/`0xDEADC0DE`）、`+40` 起逐测试 `[id][pass][got][exp]` 各 32 字节。

## 3. 三处 golden 的同一裸机测试入口

同一份 `build/firmware.bin`，三种跑法，同一份通过清单：

1. **QEMU virt（现成对照）**
   `qemu-system-riscv64 -machine virt -nographic -bios none -kernel build/firmware.bin -m 128M`
   UART 逐行输出 `RM0 T<id> PASS/FAIL`，末行 summary，退出码 66。**已取证**（2027-01-02）：146/146 全 PASS，参考日志 `results/virt-serial.log`。
2. **geek_soc64（自研 machine，GS-002~005 补丁链）**
   `qemu-system-riscv64 -machine geek_soc64 -nographic -bios build/firmware.bin -m 128M -serial file:<log> -monitor none`
   注意必须用 `-bios`（boot 走 ROM resetvec → 固件入口，`-kernel` 不加载）。已取证（2027-01-02）：144/144 全 PASS（T170/T171 无 CLINT 跳过）、退出码 66、串口全量可见，参考日志 `results/geeksoc64-serial.log`。qtest 轮询签名块与 GS-004 流程同口径。
3. **RTL（RM1 起生效）**
   testbench 用 `$readmemh` 载入 `objcopy -O verilog` 镜像，复位 PC=0x80000000，CLINT/UART/finisher 按 `MEMORY_MAP.md` 挂接；跑完比对同一签名块与同一 finisher 写入值。RM0 阶段该入口只登记约定，不声明已跑通。

对账规则：三处的 PASS/FAIL 逐测试 ID 必须一致；不一致时优先判 RTL/QEMU 差异清单（§5），禁止删测试或改期望值凑对。

## 4. 排期映射

| 里程碑 | 本清单动作 |
|---|---|
| RM0（本文件） | 探针在 QEMU virt + geek_soc64 跑通；矩阵/映射冻结 |
| RM1 | RV64I 子集：探针 T1–T53 在 RTL 通过 + ACT `rv64i/I` 接入 RISCOF |
| RM2 | T54–T171 + ACT `Zicsr/Zifencei/M/Zaamo/Zalrsc/Zca` + privilege 套件 + 错误注入红→绿 |
| RM3 | T180–T188 + ACT `Sv/ExceptionsSv/Svadu` + OpenSBI M 态接口逐项核对 |
| RM4/RM5 | 同一探针作为 RTL SoC 冒烟镜像；xv6 usertests 清单另立 |

## 5. 已知环境差异（对照时记录，不改矩阵）

- 非对齐访存：QEMU（TCG）默认允许，RTL 首版一律 trap（mcause 4/6）。ACT misalign 套件按上游免责豁免。
- `misa` 广告位：geek_soc64/virt 是 RV64GC（含 F/D/G），RTL 是 RV64IMACS——探针 T67 只断言 A/C/I/M/S 公共位。
- 时钟语义：QEMU mtime 虚拟时钟，RTL 仿真 mtime 为仿真周期计数；探针只用增量（mtime+500），不做绝对时间断言。
- A/D 位：QEMU virt 与 RTL 首版均为 Svadu 硬件置位；若 RTL 改走 Svade 必须先改矩阵 §7 并重跑探针 T187。
