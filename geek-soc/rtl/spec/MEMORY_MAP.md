# geek-soc RTL SoC 内存映射提案（MEMORY_MAP）

> 状态：**RM0 提案，非定稿**。本文件是 RTL 侧（RM1–RM4）的总线与地址规划；QEMU 侧 `geek_soc64` 的映射建模是 GS-005（geek-soc-memory-map-mmio）的交付内容。**对齐基准：以 GS-005 闭卡后的 QEMU 侧映射为唯一事实源**——本提案与 QEMU 侧不一致时，RM4 集成前必须回改本文件并重跑同一裸机测试入口，不得让 RTL 与 QEMU 各持一份地址表。
> 设计原则：共享外设（UART/CLINT/PLIC/virtio/finisher）全部沿用 QEMU `virt` 的标准地址与中断线，使 xv6 memlayout、BSP 与裸机测试在 `virt` / `geek_soc64` / RTL 三处零改动复用；RTL 专属外设只允许新增，不允许挪动共享地址。

## 1. 地址表（RM0 提案）

| 区域 | 基址 | 大小 | 说明 | xv6/BSP 依赖 |
|---|---|---|---|---|
| 复位 ROM | `0x0000_1000` | 4 KiB | 复位向量区，只含跳转桩（`auipc t0,0x4`-类）到 `0x8000_0000` | 一致（virt 同址） |
| Test Finisher | `0x0010_0000` | 4 B | sifive test 语义：`(code<<16)\|status`，`0x5555`=PASS/`0x3333`=FAIL | 裸机自检退出 |
| CLINT | `0x0200_0000` | 128 KiB | `msip` @`+0x0000`，`mtimecmp(hart0)` @`+0x4000`，`mtime` @`+0xBFF8` | 中断底座 |
| UART0 (16550) | `0x1000_0000` | 8 B | 兼容 16550 寄存器布局，无 FIFO 中断依赖 | console |
| virtio-mmio[0..7] | `0x1000_1000` | 8 × 0x200 | 与 virt 完全一致；IRQ 线 1–8 | virtio-blk |
| geek-gpio（预留） | `0x1000_8000` | 0x100 | RTL/QEMU 共同新增外设的预留窗口（virt 未占用区） | GS-010 |
| PLIC | `0x0C00_0000` | 0x600_000 | PLIC v1.0.0 布局，单 hart 两上下文（M/S） | UART/virtio 中断 |
| RAM | `0x8000_0000` | 首版 128 MiB | 核心与内核装载区；`0x8001_0000` 为探针签名块 | 全部 |
| 保留区 | `0x4000_0000`–`0x7FFF_FFFF` | — | 首版不挂设备；访问按 bus error（access fault） | xv6 不用 |

### 1.1 与 geek_soc64 现状的差异（RM0 探针实测，2027-01-02）

GS-005 闭卡后的 `geek_soc64` 与本提案 §1 表存在差异，RM4 集成前须按下表回改或对齐（差异不影响 RM0 探针——探针已做双平台自适应）：

| 项 | 本提案（对齐 virt） | geek_soc64 现状 | RM0 探针的适配 |
|---|---|---|---|
| MMIO 窗口 | 共享外设走 virt 标准地址 | 紧凑窗口 `0x10_0000`–`0x10_FFFF` | finisher `0x10_0000`、UART `0x10_1000`（regshift=0） |
| UART0 | `0x1000_0000` | `0x0010_1000` | 双候选基址探测（LSR 判定），自动命中 |
| CLINT | `0x0200_0000`（128 KiB） | **无 CLINT/ACLINT** | mtimecmp 预置 + 轮询 `mip.MTIP` 探测（未分配地址 load 静默回 0、store access fault，以 store fault 判定）；无 CLINT 跳过 T170/T171，`mip.SSIP` 注入路径不依赖 CLINT |
| Boot 路径 | `-bios` 装载 `0x8000_0000` | ROM resetvec（`0x1000`）跳转固件入口，**必须 `-bios`**（`-kernel` 不加载） | 无感知 |
| 未分配地址 | bus error（access fault） | load 静默回 0；store access fault | 见 CLINT 行探测口径 |

RTL 首版（RM1+）按本提案 §1 表实现（含 CLINT）；探针的平台探测逻辑保证同一镜像在两种形态下都能跑通。

## 2. 中断线

| 线 | 来源 | 目标 | 说明 |
|---|---|---|---|
| IRQ 1–8 | virtio-mmio[0..7] | PLIC 源 1–8 | 与 virt 一致 |
| UART0 | UART THRE/RX | PLIC 源 10 | 与 virt 一致（virt 的 UART 中断 ID 10） |
| GPIO | geek-gpio | PLIC 源 3（预留） | GS-010 定 |
| mtime | CLINT | 核心 MTIP/STIP（经 mideleg） | Sstc 不实现，S 态定时器走 mtimecmp |
| msip | CLINT | 核心 MSIP/SSIP（经 mideleg） | |

## 3. 软件契约（与 QEMU 侧共享）

- 启动契约：`-bios firmware.bin` 加载到 `0x8000_0000`，M 态从复位 ROM 跳入；RTL testbench 用 `$readmemh` 装载同一份 `objcopy -O verilog` 镜像。
- 退出契约：写 Test Finisher `0x0010_0000`；RTL testbench 将其解析为仿真结束码（66/1/2/3 与 QEMU 进程退出码同语义）。
- 探针签名块：`0x8001_0000`（见 `TEST_INVENTORY.md` §2），qtest 与 RTL testbench 同口径读取。
- 中断契约：xv6 需要的委托关系在 CSR（`mideleg`），不在设备侧；CLINT/PLIC 寄存器布局逐寄存器对齐 virt。

## 4. 变更纪律

1. 任何地址/中断线变更：先改本文件 → GS-005 QEMU 侧同步 → BSP/DTB 复核 → 重跑 RM0 探针三处对账；顺序不可倒置。
2. 本文件由 RM0（RTL 轨）起草、GS-005（QEMU 轨）闭卡时定稿；两轨各自登记变更行，避免「同一映射两处写」漂移。
3. 首版不实现：PCIe ECAM/MMIO、RTC、fw_cfg、flash 区（`0x2000_0000`）——均不在 xv6 必需路径上，登记为已知不支持项。
