# regression-deterministic-sharding-seeds

**对应教程**：<https://geek-doc.cn/eda/flow-regression-deterministic-sharding-seeds.html>（上线后生效）

多 worker 回归的两种派活方式对照实验：稳定 hash 分片（测试 ID 决定归属，
分片清单可复现）与动态领取（worker 从共享队列抢任务，归属随运行变化）。
核心问题是：分片之后，失败的种子还能不能在单进程里原样复现。

## 目录

```text
fake_sim.py            确定性假仿真器：随机源只由 test_id 决定，7/23 固定失败
runners/common.py      测试清单、sha256 稳定哈希、子进程调用约定
runners/shard_runner.py  稳定 hash 分片 runner，输出分片清单与归属日志
runners/claim_runner.py  动态领取 runner，共享队列 + 每 worker 领取计数
verify.py              四条不变量核验：覆盖、分片稳定、跨模式一致、单进程复现
snapshot.py            压缩证据快照（run-summary.tsv、checksums.json）
run.sh                 两种模式各 3 轮 + 失败复现 + 核验的一键入口
functional.sh          功能对照演示，输出供终端卡片引用
Makefile               make run / make functional / make clean
```

## 设计要点

- `fake_sim.py` 的随机数发生器只用 `random.Random("regtest:<test_id>")`
  播种，不接触 worker 编号、进程号或分片方式；同一测试在任何 runner、
  任何 worker 上的 checksum 与 rng_tag 必须逐字节相同。
- 测试 7 与 23 在固定步数报失败，失败签名是
  `sha256("fail:<id>:<first_bad>")` 的前 16 位，单进程重跑同一 ID
  必须得到同一签名与退出码 2。
- 测试 41 是长尾任务（0.6 秒），用来观察动态领取对长尾的摊薄效果；
  其余测试耗时 20–100 毫秒，由 test_id 确定。
- 稳定 hash 用 `sha256("regtest:<id>") % workers`，同一 worker 数下
  分片清单与运行次数无关。

## 复现

```bash
make run         # 6 轮派活 + 2 个单进程复现 + 不变量核验，末行 VERIFY ALL-OK
make functional  # 读取 results/latest 做功能对照展示
make clean
```

只依赖 Python 3 标准库与 bash，在 Linux 容器与 macOS 上均可运行。
完整运行约 10 秒。

## 输出约定

- `manifests/<label>/worker-<w>.txt`：稳定 hash 模式的分片清单；
- `assignments/<label>.tsv`：每轮的 worker-测试归属、退出码与墙钟；
- `results/<label>/test-<id>.json`：逐测试结果（checksum、rng_tag、状态）；
- `standalone/`：失败测试的单进程复现结果；
- `verify.log`：覆盖、分片稳定、动态归属变化、跨模式一致与复现核验结论。
