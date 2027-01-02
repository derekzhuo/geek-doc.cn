# axi-burst-splitter

AXI4 burst 分割器（4 KiB 页边界 + MAXLEN 子突发上限）的 RTL 教学实验：
`axi_burst_splitter` 把主侧一笔长突发 AR/AW 按页边界与子突发上限切成
若干串行子突发发给从机，读/写两条通路各一个 FSM。错误中止策略：

- 读通路：段内首个非 OKAY `RRESP` 拍立即对主侧发 `RLAST` 结束本笔突发，
  段内剩余拍静默排干（不转发），后续段整体跳过；
- 写通路：段内首个非 OKAY `BRESP` 后停发后续段，主侧剩余 W 拍排干，
  多个子突发的 B 聚合为对主侧的单个 B（首错误响应优先）。

## 目录

| 路径 | 说明 |
|---|---|
| `rtl/axi_burst_splitter.v` | 读/写两条通路各一个 FSM 的 burst 分割器：段长 = min(剩余, MAXLEN+1, 页剩余)、串行子突发、错误截断 + W 拍重分组、单 B 聚合 |
| `tb/tb_axi_burst_splitter.v` | 自检测试平台：从机模型（单 outstanding、确定性数据/错误函数）、两配置定向（页末恰好触发 / 跨页 / MAXLEN 分割）+ 错误中止（段内 / 末段）+ 随机 40 笔，九路监控写 `results/*.txt` |
| `ref_model.py` | 独立 Python 参考模型：从 MAR 重放段表得到期望 SAR/SAW、按确定性数据/错误函数重放期望 SR/SW/SB、MR/MB 按分割器契约推期望，逐字段对拍 |
| `run.sh` | 一键复现：`MAXLEN=15` 与 `MAXLEN=3` 两配置 + verilator lint + yosys check/stat；每配置监控流归档在 `results/mon_<tag>/` |
| `results/run1.log` | 一次完整运行的汇总日志 |
| `results/mon_len16/`、`results/mon_len4/` | 两配置各自的九路监控事件流（MAR/SAR/SR/MR/MAW/SAW/SW/SB/MB） |
| `results/vvp_*.log` / `results/check_*_stdout.log` / `results/verilator_*.log` / `results/yosys_*.log` | 各阶段原始日志 |

## 复现

```bash
bash run.sh
```

依赖：`iverilog`、`vvp`、`python3`、`verilator`、`yosys`。

## 实测结果（2027-01-02）

```
===== MAXLEN=15 (len16) =====
TB_DONE mar=28 sar=32 sr=271 mr=199 maw=28 sw=291 sb=31 mb=28 errors=0
RESULT=TB_PASS
python3 ref_model.py check 15 results/mon_len16
checks=2695 failures=0
RESULT=PASS (2695/2695)

===== MAXLEN=3 (len4) =====
TB_DONE mar=28 sar=63 sr=220 mr=199 maw=28 sw=226 sb=63 mb=28 errors=0
RESULT=TB_PASS
python3 ref_model.py check 3 results/mon_len4
checks=2505 failures=0
RESULT=PASS (2505/2505)
```

`run.sh` 同时跑 `verilator --lint-only`（两配置各 0 error/0 warning，仅豁免
WIDTH 类提示）与 `yosys ... check -assert; stat`（断言错误 0，270 个通用单元）。

## 契约速查

- 段长 `seg_len = min(剩余拍数, MAXLEN+1, (0x1000 - addr[11:0])>>2)`；每段独立发
  SAR/SAW（AxLEN = 段拍数-1），段与段串行，上一段收尾后才发下一段。
- 读：从机侧每个子突发完整收发（SR 每段末拍 `RLAST=1`）；主侧 `MR` 的
  `RLAST` 只在整笔主突发结束（或错误截断拍）为 1。
- 错误（读）：错误拍照常转发并把 `m_rlast` 拉高，段内剩余拍在 DUT 内部排干。
- 错误（写）：错误段之后不再发新段；已排队的 W 拍全部发完并接受 B；
  对主侧只回一个 B，resp 取首个非 OKAY（无错误则 OKAY）。
- 首版边界：单时钟、`AxSIZE` 固定 4 字节全宽（WSTRB 全 1）、不做写数据
  重缓冲（W 拍原样按段重新分组 wlast）、ID 原样透传不重映射。
