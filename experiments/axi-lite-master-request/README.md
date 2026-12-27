# AXI-Lite 主机发起模块：单读写事务、超时与 outstanding=1

配套主站文章：`soc-qemu/components/axi-lite-master-request.md`。

本实验实现一个最小 AXI-Lite 主机发起模块：上层通过命令口（`cmd_valid/cmd_ready` + 读写/地址/数据/选通）发起一笔读或写，模块按五通道握手发出请求，等待 `BVALID` / `RVALID` 并回传 `resp_code`（BRESP/RRESP 原样）与 `resp_rdata`。一次只允许一笔在途（outstanding = 1）；进入等响应后连续 `TIMEOUT_CYCLES` 拍没看到 VALID 就超时放弃并上报 `resp_timeout`；`resp_allow=0` 时主机侧压住 `BREADY/RREADY` 反压从机，此时 VALID 已到就不计超时。对端直接复用 R047 的从机 `axi_lite_slave_resp.v`，中间垫一层 `fault_slave_wrap.v` 做故障注入。

## 文件清单

| 路径 | 说明 |
|---|---|
| `rtl/axi_lite_master_req.v` | 主设计：五状态机（IDLE / WR_REQ / WR_RESP / RD_REQ / RD_RESP）；AW、W 各自握手；等响应计 `to_cnt`；超时给出单拍 `resp_valid + resp_timeout`；空闲态不拉 `bready/rready`，晚到的响应不会被吞 |
| `rtl/fault_slave_wrap.v` | 故障注入包装层，包住 R047 从机：`0` 直通、`1` SLOW（请求 READY 晚 3 拍 + BVALID/RVALID 晚 4 拍）、`2` DROP_B（写响应永不送达）、`3` DROP_R（读响应永不送达） |
| `rtl/axi_lite_slave_resp.v` | 从 R047 原样复制的 AXI-Lite 从机（16 读写 + 16 只读 + 未映射空洞，OKAY/SLVERR/DECERR，未对齐与 WLAST=0 回 SLVERR） |
| `tb/tb_axi_lite_master_req.v` | 自校验 TB：独立参考模型 + 每拍断言；9 个定向相位 + 3003 拍随机（正常/SLOW 混合、随机 `resp_allow`） |
| `run.sh` | 一键复跑：Verilator lint → Yosys 通用单元统计 → iverilog/vvp 仿真 |
| `results/run1.log` | 固定工具版本下的完整真实输出（45 行） |

## 复跑

```bash
cd experiments/axi-lite-master-request
bash run.sh
```

依赖：Icarus Verilog 13.0（`iverilog -g2005 -Wall`）、Verilator 5.054、Yosys 0.47。

## 主机契约

| 契约 | 规则 | 对应验证 |
|---|---|---|
| 单笔在途 | 接受一条命令后 `cmd_ready=0`，直到结果脉冲那一拍才回 1 | `directed_outstanding1` + 每拍 `cmd_ready === ~busy` |
| 请求保持 | `AWVALID/WVALID/ARVALID` 拉高后保持到各自 `READY` 握手，负载不变 | SLOW 相位与随机相位每拍保持断言 |
| 读写互斥 | 同一时刻不会既发读又发写 | 每拍 `!(m_arvalid && (m_awvalid \|\| m_wvalid))` |
| 响应透传 | `resp_code` 等于 `BRESP`/`RRESP`，读数据等于 `RDATA`，写结果 `rdata=0` | 参考模型逐笔比对 |
| 超时 | 等响应期间连续 `TIMEOUT_CYCLES=16` 拍无 VALID 则超时，`resp_timeout=1`、`resp_code=0` | 两个超时相位 + 计数 `nocnt == 16` 断言 |
| 主机侧反压 | `resp_allow=0` 时 `BREADY/RREADY=0`；VALID 已到不计超时 | `directed_resp_hold` |
| 不吃晚到响应 | 空闲态 `bready/rready=0`，超时后出现的 BVALID 不触发结果 | `directed_timeout_write` 尾段 |

## 实测结果（本机 macOS x86_64，2026-12-28）

- 总结果：`RESULT=PASS checks=24521 fails=0`，10 个相位（9 定向 + 1 随机）。
- 定向相位共 919 项检查：写读回环 59、只读寄存器读 32、SLVERR 三类 113、DECERR 两类 60、SLOW 反压写延迟 10 拍 160、主机侧压 BREADY 6 拍 118、写超时 16 空白拍 195、读超时 16 空白拍 119、outstanding=1 第二笔命令被挡 2 拍 63。
- 随机相位：3003 拍、222 笔写、271 笔读、23602 项检查；响应 `okay=358 slverr=81 decerr=69`，超时 2（来自两个定向相位）；握手计数 `aw=230 w=230 b=229 ar=280 r=279`（写 230 笔中 1 笔超时故 b 握手 229，读 280 笔中 1 笔超时故 r 握手 279）。
- Verilator 5.054 lint 零告警（`VERILATOR_LINT=PASS`）。
- Yosys 0.47 `proc; opt; stat`（`axi_lite_master_req`）：111 个通用单元（`$sdffe` 14、`$sdff` 1、`$mux` 44、`$pmux` 11、`$ne` 11、`$eq` 5、`$and` 6、`$or` 2、`$not` 1、`$add` 1、`$logic_not` 1、`$reduce_and` 9、`$reduce_bool` 5）。
- 临时变异对照（不在仓库内）：去掉超时判定 → `RESULT=FAIL fails=5 timeouts=0`；`cmd_ready` 恒 1 → `RESULT=FAIL fails=2385`。

说明：以上为 iverilog 功能级仿真与 Yosys 通用单元计数，不含工艺库时序、面积、最高频率或硅后测量；从机 RTL 来自 R047，地址窗口与错误规则见该实验 README。
