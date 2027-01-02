# axi-id-remap-interleaving

AXI4 读通路 ID 重映射与交织（outstanding 事务表）的 RTL 教学实验：
`axi_id_remap` 把主侧 `m_arid` 经 4 项重映射表换成内部 slave ID，用
「per-slave-ID 计数 + owner」事务表做多 ID 交织响应回填，同 ID 严格保序、
不同 ID 乱序完成；表满经 `m_arready` 反压，重映射冲突（两个主 ID 映到同一
slave ID 且同时在途）拒绝接收并给出 `remap_conflict` 脉冲。

## 目录

| 路径 | 说明 |
|---|---|
| `rtl/axi_id_remap.v` | ID 重映射 + outstanding 事务表顶层（读通路）：动态冲突拒绝、表满反压、RLAST 才释放表项、R 数据旁路转发（零重排延迟） |
| `tb/tb_axi_id_remap.v` | 自检测试平台：乱序从机模型（per-sid FIFO + 轮转仲裁）、四阶段（remap）/三阶段（conflict）定向+随机、监控写 `results/*.txt` |
| `ref_model.py` | 独立 Python 参考模型：从 MAR/SAR/SR 重放出期望的 MR 流，逐字段对拍 |
| `run.sh` | 一键复现：`remap` 与 `conflict` 两种模式 + `MUTANT=1` 变异阴性对照 + verilator lint + yosys check/stat |
| `results/run1.log` | 一次完整运行的汇总日志 |
| `results/master_ar.txt` / `results/slave_ar.txt` / `results/slave_r.txt` / `results/master_r.txt` | 最近一次仿真的四路监控事件流 |
| `results/vvp_*.log` / `results/check_*.log` / `results/verilator_*.log` / `results/yosys_*.log` | 各阶段原始日志 |

## 复现

```bash
bash run.sh
```

依赖：`iverilog`、`vvp`、`python3`、`verilator`、`yosys`。

## 实测结果（2027-01-02）

```
===== MODE=0 NENT=8 (remap) =====
PHASE=P1 reorder_events=3 mar=4 PASS          # 多 ID 乱序响应可见
PHASE=P2 same_id_beats=6 PASS                 # 同 ID 严格保序
PHASE=P3 random_txn=30 mar=30 mr=83 drained=PASS
PHASE=P4 resp_passthrough_beats=3 PASS        # SLVERR 与数据逐拍透传
RESULT=PASS (100/100)

===== MODE=1 NENT=4 (conflict) =====
PHASE=P1c conflict_refused_win=24 conflict_pulses=24 PASS
PHASE=P2c tbl_full_refused_win=16 refused_cycles=43 PASS
RESULT=PASS (405/405)

===== MUTANT=1（owner 路由故意破坏，参考模型必须抓到）=====
RESULT=FAIL failures=45
```

`run.sh` 同时跑 `verilator --lint-only`（两种 NENT 配置各 0 error）与
`yosys ... check -assert; stat`（断言错误 0，150 个通用单元）。

## 契约速查

- `s_arid = remap_map[m_arid]`；AR 在「目标 slave ID 无异主在途」且「表未满」时才接收，且与下游 `s_arready` 同拍转发。
- 同一 `m_arid` 可连续在途（per-sid 计数增长），同 ID 响应天然按序回到主侧。
- `s_rid` 逐拍查表得 `m_rid`，`rdata/rresp/rlast` 旁路透传；表项仅在 `RLAST` 拍释放。
- 首版边界：只做读通路（写路径对称，留待后续卡）、单时钟、`AxSIZE` 固定 4 字节全宽、不做 ID 位宽扩展级联。
