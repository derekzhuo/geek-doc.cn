# 结构化 scoreboard 日志与失败用例重放实验（structured-scoreboard-log-replay）

**对应教程**：https://geek-doc.cn/eda/flow-structured-scoreboard-log-replay.html （上线后生效）

同一个确定性的事务级 scoreboard，在注入故障后分别用两种风格打印日志，回答一个验证工程问题：
随机回归在某条事务上报错后，为什么带 seed、周期、事务 ID 的结构化日志能直接重建出单测重放命令，
而自由文本错误行只能让人回去翻整段回归输出。

## 目录结构

```text
src/scoreboard.hpp   确定性 LCG 激励生成器、参考模型、带故障注入的 DUT 模型与比较结构
src/main.cpp         命令行仿真：text/json 两种日志、单事务重放、周期截断、故障开关
replay.sh            从结构化日志提取首个失配字段，重建并执行单事务重放命令
run.sh               三种子各跑 text/json 全程，再做重放、负样例与确定性对照
verify.sh            隔离副本重跑并执行 36 项确定性断言
matrix.tsv           一次真实运行的快照数据
```

## 两种日志与重放

仿真用 LCG 按 `--seed` 生成 200 条事务，参考模型给出期望值，DUT 在 `--fault` 指定的事务 ID
上翻转结果最低位制造一次失配。

- 自由文本（`--format text`）：只打印 `got/expected`，不含 seed、周期、事务 ID 与地址，
  无法从这一行机械重建失败用例。
- 结构化（`--format json`）：每条失配输出一行 JSON，带 `seed/cycle/txn_id/addr/op/got/expected`。
- `replay.sh` 解析首个失配行，重建 `sim --seed S --single-txn T --fault T --format json`，
  重放只检查这一条事务（`checked=1`），且 `got/expected` 与全程运行逐字段一致。

三粒种子（7、123、2026）证明重放不是硬编码：故障事务同为 42，但各种子的失配数值不同，
重放都能精确复现。无故障运行（`--fault -1`）没有失配行，`replay.sh` 以退出码 3 拒绝生成重放命令、
也不产生重放输出，这是防止「干净日志被误重放」的负样例。

## 运行方式

```bash
make run      # 生成 matrix.tsv 与 run-evidence/
make verify   # 隔离临时副本里重跑并校验，末尾应输出 checks pass=36 fail=0 / VERIFY ALL-OK
```

需要 g++（C++17）、bash 与 sed；参考环境为 Ubuntu 24.04 容器（Linux x86_64）。

## 断言覆盖什么

`verify.sh` 共 36 项，全部针对确定性事实，不测量、也不声称任何耗时节省：

- 三粒种子的 text/json 各报恰好 1 次失配；text 日志无 `seed/txn_id/cycle` 字段、json 必有；
- 每次重放只检查 1 条事务，且 `got/expected` 与全程运行完全相同，故障表现为恰好 1 个比特翻转；
- 三粒种子的失配值互不相同，排除硬编码常量；全程 `checked=200` 对重放 `checked=1`；
- 无故障日志触发 `NO_MISMATCH` 退出码 3 且不产生重放文件；
- 同种子两次结构化日志逐字节一致。
