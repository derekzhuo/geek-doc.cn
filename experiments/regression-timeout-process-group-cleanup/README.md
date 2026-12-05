# 回归超时后的进程组清理实验

**对应教程**：<https://geek-doc.cn/concepts/process/regression-timeout-process-group-cleanup.html>（上线后生效）

回归作业超时后，`timeout` 能不能把仿真器派生的所有子进程一起收掉？本实验用一个会派生两类 worker 的假仿真器对照三种回收方案，全部结论由进程表前后快照与退出码核验支撑，不依赖真实 EDA 工具。

## 被测对象

- `fake_sim.sh`：假仿真器，派生两个 worker 后 `wait` 挂起。
  - `hang_worker.sh`：普通子进程，继承作业的进程组（`lc033-hang-sleep` 标记名）。
  - `daemon_worker.sh`：经 `setsid` 进入独立会话，模拟逃逸出进程组的守护型 helper（`lc033-daemon-sleep` 标记名）。
  - `hang` 模式 worker 睡 30 秒制造超时；`fast` 模式 0.3 秒正常退出，验证不误杀。

## 三个方案

| 方案 | 脚本 | 做法 |
|---|---|---|
| A 裸 timeout | `run_bare_timeout.sh` | `timeout -s TERM 2s fake_sim.sh`，不做额外处理 |
| B 进程组封装 | `run_pgroup.sh` | `setsid` 建独立进程组，看门狗对负 PGID 发 TERM，1 秒后 KILL 兜底 |
| C 清理脚本 | `run_trap.sh` + `trap_inner.sh` | 外层仍用 timeout，内层注册 TERM trap，按进程树递归回收（先子后父）再补组 KILL |

## 运行

```bash
make run         # 3 方案 × hang/fast 全矩阵 + 14 条机械核验，末行 VERIFY ALL-OK
make functional  # 带进程表快照的功能对照演示
```

## 实测结论（2026-12-06，geek-eda:ccache 容器）

- A/hang：退出码 124，组内 worker 被 timeout 的进程组语义收掉，但 setsid helper 被 1 号进程收养后残留（`PPID=1`、独立 PGID、`Ss` 态）。
- B/hang：退出码 143，负 PGID 击杀覆盖整个作业组，仍触达不到独立会话里的 helper，残留 1 个。
- C/hang：退出码 124，trap 内递归进程树回收，含逃逸 helper 在内零残留。
- 三个方案的 fast 用例全部退出码 0、零残留，清理逻辑不会误杀正常作业。
- 每次用例结束后由安全网 `force_reap` 清场，终态进程表零 marker 进程，机器上不遗留作业。

## 目录说明

`results/` 为本地运行产物（已 gitignore），含每个用例的完整日志、`matrix.tsv` 与 `results/latest` 软链。
