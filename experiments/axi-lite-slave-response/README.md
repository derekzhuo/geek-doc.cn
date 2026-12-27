# AXI-Lite 从机响应生成模块：五通道握手、错误响应与写响应时机

配套主站文章：`soc-qemu/components/axi-lite-slave-response.md`。

本实验实现一个最小 AXI-Lite 从机响应生成模块：AW / W / B / AR / R 五个通道各自握手，写地址与写数据独立到达、先到者进缓冲，两者都握手之后才在下一拍给出写响应（BVALID + BRESP）；读通道在 AR 握手后的下一拍给出 RVALID + RDATA + RRESP。地址窗口内划分读写寄存器区、只读寄存器区和未映射空洞，分别返回 OKAY / SLVERR / DECERR，未对齐地址与 WLAST 未置位的写拍返回 SLVERR。TB 用独立参考模型逐拍对拍，并配一个「W 一到就给 B、BRESP 恒 OKAY」的阴性对照。

## 文件清单

| 路径 | 说明 |
|---|---|
| `rtl/axi_lite_slave_resp.v` | 主设计：五通道握手；AW/W 独立缓存；`wr_done` 后下一拍拉高 `bvalid`；`resp_of` 译码返回 OKAY/SLVERR/DECERR；WSTRB 字节写；错误响应不落盘、读数据为 0 |
| `rtl/bad_resp_early_b.v` | 阴性对照：W 握手当拍就决定回 B（不等 AW），且 BRESP 恒为 OKAY |
| `tb/tb_axi_lite_slave_resp.v` | 自校验 TB：每拍断言 BVALID/RVALID 时机、BRESP/RRESP、RDATA、反压期保持；定向 8 个相位 + 3000 拍随机反压 + 阴性对照 |
| `run.sh` | 一键复跑：Verilator lint → Yosys 通用单元统计 → iverilog/vvp 仿真 |
| `results/run1.log` | 固定工具版本下的完整真实输出 |

## 复跑

```bash
cd experiments/axi-lite-slave-response
bash run.sh
```

依赖：Icarus Verilog 13.0（`iverilog -g2005 -Wall`）、Verilator 5.054、Yosys 0.47。

## 地址窗口与响应规则（12 位本地地址）

| 地址范围 | 访问 | 响应 | 说明 |
|---|---|---|---|
| `0x000-0x03F` | 读 / 写 | OKAY | 16 个 32 位读写寄存器，序号 `addr[5:2]`，字节写由 `WSTRB` 控制 |
| `0x040-0x07F` | 读 | OKAY | 16 个只读寄存器，读回 `0xA5A50000 | addr[5:2]` |
| `0x040-0x07F` | 写 | SLVERR | 只读寄存器拒绝写入，值不变 |
| `0x080-0xFFF` | 读 / 写 | DECERR | 本地窗口内未映射空洞 |
| 任意地址低 2 位非零 | 读 / 写 | SLVERR | 未对齐优先于地址译码，写不落盘、读数据为 0 |
| 写拍 `WLAST=0` | 写 | SLVERR | 单拍帧错误，写不落盘 |

握手约定：

- `bvalid` / `rvalid` 均来自寄存器，不组合依赖 `bready` / `rready`；
- `bvalid` 拉高期间 `awready` / `wready` 为 0，`rvalid` 拉高期间 `arready` 为 0（写、读各 outstanding = 1，读可独立于被反压的写响应完成）；
- 写响应时机：`AW` 与 `W` 两个握手都完成后的下一拍 `bvalid=1`；只握手其中一个时 `bvalid` 保持 0；
- 反压期（`valid=1 && ready=0`）响应码与读数据保持不变。

## 实测结果（本机 macOS x86_64，2026-12-28）

- 总结果：`RESULT=PASS checks=16545 fails=0`，写 886 笔、读 852 笔。
- 定向 8 个相位（共 128 拍、569 项检查）：AW 先到等 W、W 先到等 AW、同拍 AW+W、`WLAST=0`、未对齐读写、只读寄存器写、未映射空洞、零 READY 反压、16 笔背靠背写（每笔 2 拍，写后逐个读回）。
- 随机阶段（3000 拍激励 + 3 拍排空，15955 项检查）：859 笔写、823 笔读；
  BRESP `okay=396 slverr=362 decerr=101`，RRESP `okay=525 slverr=179 decerr=119`；
  反压拍数 `b_cycles=873`（最长连续 5 拍）、`r_cycles=785`（最长连续 8 拍）；
  写侧到达顺序 `aw_first=118 w_first=90 same_cycle=651`。
- 阴性对照（与主 DUT 同激励）：只握手 W 时对照模块提前给出 `bvalid`，未映射地址 `0x080` 返回 OKAY；主 DUT 同激励下等 AW 补齐后才给 B，且返回 DECERR。
- Verilator 5.054 lint 两个模块零告警（`VERILATOR_LINT=PASS`）；Yosys 0.47 `proc; opt; stat`：`axi_lite_slave_resp` 125 个通用单元（含 1 个 `$memrd`、20 个 `$memwr_v2`、11 个 `$sdffe`、64 个 `$mux` 等）。

说明：以上为 iverilog 功能级仿真与 Yosys 通用单元计数，不含工艺库时序、面积或硅后测量；寄存器堆在 Yosys 中保留为 memory（`$memrd` / `$memwr_v2`），未展开为触发器。
