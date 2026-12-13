# failed-first-regression-ordering-feedback

**对应教程**：<https://geek-doc.cn/eda/flow-failed-first-regression-ordering-feedback.html>（上线后生效）

回归测试执行顺序的对照实验：固定顺序基线 vs 失败优先排序（按历史失败的
指数衰减权重重排执行次序）。核心问题是：用历史失败信息让高风险测试先跑，
能不能更早暴露失败，同时不改变一轮回归最终的通过/失败集合。

## 目录

```text
tests.py        24 个确定性伪测试：耗时梯度、稳定失败、新增失败、flaky、全通过
runner.py       两种排序策略的回归 runner，逐轮输出 JSONL 与执行次序 TSV
verify.py       不变量核验（排列、集合一致、执行计数）与跨 sweep 中位数汇总
run.sh          5 个 sweep × 8 轮 × 2 策略的全量入口
functional.sh   单 sweep 4 轮功能演示，输出供终端展示
Makefile        make run / make functional / make clean
results/        真实运行产物（JSONL、汇总 TSV、完整日志）
```

## 设计要点

- 测试结果是 `(test_id, round)` 的纯函数：稳定失败 T03/T17 每轮必挂；
  T10 从第 3 轮起新增失败；T07/T19 按 sha256 哈希确定性间歇失败（约 40% 轮次）；
  其余测试始终通过。两种策略面对逐轮完全相同的结果。
- 失败优先权重按指数衰减计算：`score = Σ fail(k) · 0.5^(age)`，
  稳定失败预灌 3 条历史失败；同权按测试 ID 升序兜底，排序完全确定。
- 每个测试每轮恰好执行一次，排序只改次序不改集合；`verify.py` 机械核验
  执行序列是排列、两策略同轮 PASS/FAIL 集合一致、8 轮每测试执行 8 次（无饿死）。

## 复现

```bash
make run          # 约 10 分钟，末行输出 [verify] ALL CHECKS PASSED
make functional   # 约 1 分钟的 4 轮演示
```

仅依赖 Python 3 标准库；参考运行环境为 Docker 镜像 geek-eda:ccache
（Python 3.12.3 / bash 5.2.21 / Verilator 5.020 / g++ 13.3.0 / 12 核）。
