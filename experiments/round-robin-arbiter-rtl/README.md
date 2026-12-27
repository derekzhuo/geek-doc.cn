# 轮询仲裁器（Round-Robin）：指针更新点、同负载与突发下的公平对照

配套主站文章：`soc-qemu/components/round-robin-arbiter-rtl.md`。

本实验在固定优先级仲裁器（R045）同一套端口契约上实现 4 主轮询仲裁：空闲时从 one-hot 指针 `ptr` 指向的主开始环形找第一个请求者，授权后在同一上升沿把指针推到赢家的下一位；grant 保持与同拍交接沿用原契约。TB 用独立参考模型逐拍对拍，另配「固定优先级」与「指针卡死」两个同激励对照，实测同负载与突发两种负载下的 grant 顺序、每主授权次数、最大等待拍数和互斥断言。

## 文件清单

| 路径 | 说明 |
|---|---|
| `rtl/round_robin_arbiter.v` | 主设计：`N` 参数（默认 4）；mask 屏蔽指针以下位，两段优先级链（高位段优先、空则回绕），`locked/owner` 保持，`ptr` 在赢家被锁存的同一上升沿更新为 `rotl1(grant)` |
| `rtl/fixed_priority_arbiter.v` | 对照 1：R045 固定优先级仲裁器（同端口契约，只换选人规则） |
| `rtl/bad_rr_stuck_pointer.v` | 对照 2（阴性）：轮询仲裁器忘了推进指针，`ptr` 永远停在 `0001`，选人退化为固定优先级 |
| `tb/tb_round_robin_arbiter.v` | 自校验 TB：定向指针 / 同负载闭环事务 / 突发 / 指针卡死对照，逐拍断言 + 参考模型 + 公平判据 |
| `run.sh` | 一键复跑：Verilator lint → Yosys 通用单元统计 → iverilog/vvp 仿真 |
| `results/run1.log` | 固定工具版本下的完整真实输出 |

## 复跑

```bash
cd experiments/round-robin-arbiter-rtl
bash run.sh
```

依赖：Icarus Verilog 13.0（`iverilog -g2005 -Wall`）、Verilator 5.054、Yosys 0.47。

## 契约与指针更新点

- **选人**：`mask = ~(ptr - 1)` 把指针以下的位屏蔽；`req & mask` 非空时取其中最低置位，为空则从 bit0 起回绕取最低置位。
- **保持**：`locked && |(req & owner)` 时 `grant = owner`，与固定优先级版完全相同，晚到的高位请求不能抢占。
- **指针更新点**：在 `owner <= grant` 的同一个上升沿执行 `if (|grant) ptr <= rotl1(grant)`——赢家的下一位成为下一次选人的起点；无授权时指针不动；保持期间 `grant == owner`，`rotl1(owner)` 恒等于当前 `ptr`，所以保持期指针自然不变。复位后 `ptr = 0001`（m0 起步）。

## 实测结果（本机 macOS x86_64，2026-12-28）

- 总结果：`RESULT=PASS checks=14563 fails=0`。
- 定向（11 拍，189 项检查）：m2 独占拿到 `0100` 后，撤请求再来 `req=1111` 得到 `grant=1000`（m3 起步，指针停在 m2+1）；m3 之后再 `req=1111` 回绕到 `0001`（m0）；`req=1110`（m0 撤）当拍交给 m1 `0010`。
- 同负载（闭环：每主拿到授权后歇 1 拍再请求，400 拍，6407 项检查）：
  - 轮询：`grants m0..m3=100/100/100/100`，`max_wait_cycles=3`（= N-1 上界），`starved=0`，`fair=PASS`；前 8 个 grant `m0,m1,m2,m3,m0,m1,m2,m3`。
  - 固定优先级：`grants m0..m3=200/200/0/0`，`max_wait_cycles=400`（到窗口结束仍在等），`starved=2`，`fair=FAIL`；前 8 个 grant `m0,m1,m0,m1,m0,m1,m0,m1`。
- 突发（4 主同时拉高 10 拍、同时撤 2 拍，40 个突发共 480 拍，7967 项检查，开环同激励）：
  - 轮询：`bursts_won=10/10/10/10`，`grants=100/100/100/100`，`max_wait_bursts=3`、`max_wait_cycles=36`（3 × 12 拍），`starved=0`。
  - 固定优先级：`bursts_won=40/0/0/0`，`grants=400/0/0/0`，`max_wait_bursts=40`、`max_wait_cycles=480`，`starved=3`。
- 指针卡死阴性对照（同负载 400 拍）：`grants m0..m3=200/200/0/0`，`max_wait_cycles=400`，`starved=2`，`fair=FAIL`，`flagged=1`。
- Verilator 5.054 lint 三个模块零告警（`VERILATOR_LINT=PASS`）；Yosys 0.47 `proc; opt; stat`：`round_robin_arbiter` 32 个通用单元（`$and` 8、`$logic_and` 1、`$mux` 3、`$not` 7、`$or` 5、`$reduce_or` 4、`$sub` 1、`$sdff` 2、`$sdffe` 1）。

说明：以上为 iverilog 功能级仿真与 Yosys 通用单元计数，不含工艺库时序、面积或硅后测量；`max_wait_cycles` 是「请求中但未获授权」的连续拍数最大值（同负载闭环模型里请求一直保持到获授权，固定优先级的 m2/m3 到窗口结束仍在等待，所以记为 400 而非无穷）；突发场景的等待按「连续未赢得的突发数 × 12 拍」计（没赢过的记到窗口结束）。
