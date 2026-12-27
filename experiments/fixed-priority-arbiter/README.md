# 固定优先级仲裁器：同拍请求、grant 保持与长期高压饥饿反例

配套主站文章：`soc-qemu/components/fixed-priority-arbiter.md`。

本实验实现 4 主固定优先级仲裁器（编号越小优先级越高），用独立参考模型逐拍对拍；定向验证同拍请求当拍选最高、grant 保持不被插队抢占与同拍无缝交接；多主随机请求跑 2000 拍并用断言盯住共 34024 项检查；另用 3000 拍持续全请求展示低优先级 3 主 0 授权的饥饿反例，并用「直接 grant=req」的多授权故障模块作阴性对照。

## 文件清单

| 路径 | 说明 |
|---|---|
| `rtl/fixed_priority_arbiter.v` | 主设计：`N` 参数（默认 4），固定优先级链组合选人 + `locked`/`owner` 锁存保持；`req` 为高即请求，`grant` 独热，持有者不撤 `req` 不换主 |
| `rtl/bad_arbiter_multi_grant.v` | 阴性对照：`grant = req`，不做优先级挑选与互斥屏蔽，多主同时请求时多根 grant 同时为 1 |
| `tb/tb_fixed_priority_arbiter.v` | 自校验 TB：独立参考模型逐拍对拍 + 同拍/保持/交接定向 + 随机 2000 拍 + 长期高压 3000 拍 + 多授权对照 256 拍 |
| `run.sh` | 一键复跑：Verilator lint → Yosys 通用单元统计 → iverilog/vvp 仿真 |
| `results/run1.log` | 固定工具版本下的完整真实输出 |

## 复跑

```bash
cd experiments/fixed-priority-arbiter
bash run.sh
```

依赖：Icarus Verilog 13.0（`iverilog -g2005 -Wall`）、Verilator 5.054、Yosys 0.47。

## 实测结果（本机 macOS x86_64，2026-12-28）

- 总结果：`RESULT=PASS checks=34024 fails=0`。
- 同拍请求/交接（7 拍，51 项检查）：`req=1111` 当拍输出 `grant=0001`（m0）；m0 撤请求当拍 `req=1110 -> grant=0010`（m1）。
- grant 保持定向（8 拍，61 项检查）：m2 持有时 `req=0101` 仍 `grant=0100`；`hold_cycles=4`，`preempt_blocked=3`。
- 多主随机（种子 `C0FFEE42`，2000 拍，12909 项检查）：`grants_m0=688 grants_m1=578 grants_m2=384 grants_m3=228`，`hold_cycles=907`，`preempt_blocked=371`。
- 长期高压饥饿（`req=1111` 持续 3000 拍，21001 项检查）：`grants_m0=3000 grants_m1=0 grants_m2=0 grants_m3=0`，3 个低优先级主全部 0 授权。
- 多授权阴性对照（种子 `5EED1234`，256 拍）：`multi_grant_cycles=163 flagged_by_onehot0=163 single_grant_cycles=73`；`req=1111` 时 `bad_grant=1111`。
- Verilator 5.054 lint 零告警（`VERILATOR_LINT=PASS`）；Yosys 0.47 `proc; opt; stat`：17 个通用单元（`$and` 4、`$logic_and` 1、`$mux` 2、`$not` 3、`$or` 2、`$reduce_or` 3、`$sdff` 2）。

说明：以上为 iverilog 功能级仿真与 Yosys 通用单元计数，不含工艺库时序、面积或硅后测量；`$sdff` 为寄存器位合并后的单元计数，不能换算成频率或功耗。
