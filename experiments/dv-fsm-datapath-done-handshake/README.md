# FSM 与迭代乘法数据通路的完成握手

对应教程：https://geek-doc.cn/chip-design/verification/dv-fsm-datapath-done-handshake.html

这个实验用 4 位迭代乘法器检查启动、暂存、数据通路完成和对外完成通知之间的契约。testbench 不读取 FSM 状态作为期望值，只根据驱动的请求维护待接收队列和在途队列，并检查 `accept`、`done`、`product`、脉冲宽度与超时。

## 接口约定

- `start` 的一次 `0 -> 1` 上升沿表示一笔请求；持续为高只算一笔，下一笔必须先撤销再拉高。
- RUN 或等待 `dp_done` 撤销期间可以暂存一笔请求。当前运算未结束且 pending 已满时再来新请求，会产生 `overflow` 并拒绝最新请求；WAIT_LOW 取走旧 pending 的同拍若有新上升沿，新请求会写回刚释放的 pending 槽位，不算溢出。
- `HOLD_DONE=0` 时，数据通路完成信号 `dp_done` 为单拍脉冲；`HOLD_DONE=1` 时，它保持到 `done_ack` 清除。
- 无论 `dp_done` 是脉冲还是电平，控制器对外的 `done` 都必须是每笔一个时钟周期的脉冲。控制器要等保持型 `dp_done` 变低后才能启动下一笔，避免把旧完成信号误当成新事务的完成。
- 结果按请求顺序返回，不支持乱序和多笔在途。

这些约定是本实验为了隔离问题作出的选择，不是所有启动接口的通用定义。若 `start` 是 valid、`ready` 决定接收，或系统允许持续背压和多笔排队，应改用相应握手与队列模型。

## 环境

- Icarus Verilog 13.0 stable
- Python 3.13
- cocotb 2.1.0

先在本目录建立独立 Python 环境，避免把 cocotb 装入系统 Python：

```bash
python3 -m venv .venv
. .venv/bin/activate
python -m pip install cocotb==2.1.0
```

## 运行

```bash
make test       # 两种 dp_done 形态各跑六个场景，应当全部通过
make negative   # 三个故障注入均应失败，且失败类型必须匹配预期
make all        # 正向与负向顺序执行；全部符合预期时返回 0
```

也可以指定已有的解释器：

```bash
make test PYTHON=/path/to/venv/bin/python
```

单独运行一个变体：

```bash
python3 run.py \
  --name pulse-back-to-back \
  --hold 0 \
  --tests test_completion_back_to_back
```

故障宏：

- `BAD_LEVEL_START`：在 IDLE 直接把持续 `start` 当成新启动，产生额外请求。
- `BAD_DONE_REPEAT`：把 `dp_done` 直接覆盖到对外 `done`，保持型完成信号会造成重复完成。
- `BAD_DROP_REQUEST`：忽略 RUN 和完成等待期间的新请求，第二笔请求最终超时。

正向矩阵除持续 start、RUN 中暂存和完成采样边界外，还包括：

- `test_wait_low_request`：第二笔在 WAIT_LOW 到达；单拍模式直接启动，保持模式先暂存。
- `test_wait_low_drain_back_to_back`：第三笔与旧 pending 的释放同拍到达，必须重新填满 pending，不能静默丢弃。
- `test_pending_overflow`：第三笔在 pending 已满的第 5 拍到达，测试要求该拍出现一次 `overflow`，且只完成前两笔。

## 实测结果

2026-12-20，macOS 26.5.2 / x86_64，Icarus Verilog 13.0，cocotb 2.1.0。

| 变体 | 原始仿真状态 | 关键结果 |
|---|---:|---|
| `positive-pulse` | 0 | 6 个测试通过、0 跳过；14 笔应接纳事务及 14 次结果比较正确，第 5 拍预期 overflow 正确 |
| `positive-level` | 0 | 6 个测试通过、0 跳过；14 笔应接纳事务及 14 次结果比较正确，第 5 拍预期 overflow 正确 |
| `bad-level-start` | 1 | 第 9 拍出现无待接收请求的 `accept`，共观察 3 次启动而非 2 次 |
| `bad-done-repeat` | 1 | 第 7、8 拍连续对外完成，随后第 15、16 拍再次重复 |
| `bad-drop-request` | 1 | 100 拍超时，仅完成 1/2 笔，仍有 1 笔待接收 |

`run.py` 会解析 cocotb 的 results XML；实际测试数必须等于命令行请求数，存在 failure、error 或 skip 都返回非零。`run.sh` 对负向变体还要求日志出现对应诊断，并且 XML 恰好为 `tests=1 failures=1 errors=0 skipped=0`，因此编译失败、测试未加载或无关错误不会被误认为有效的故障反例。

## 文件

- `mul_top.sv`：迭代乘法数据通路、请求暂存、FSM 和三个故障宏。
- `test_mul_done.py`：定向激励、双队列 scoreboard、超时与逐拍事件 CSV。
- `run.py`：cocotb runner、参数/宏构建和结果 XML 状态检查。
- `run.sh`：正向矩阵与三个预期失败的负向对照。
- `logs/`：每个变体的完整 cocotb 日志。
- `results/summary.txt`：各变体退出码与负向诊断匹配结果。
- `results/events/`：逐拍 `start`、`accept`、`dp_done`、`done`、`overflow` 和 `product` 记录。

`sim_build/`、`__pycache__/`、波形和 results XML 都是可重新生成的运行产物，不需要随实验源码保存。
