# xargs 与 GNU parallel 回归日志对照实验

**对应教程**：<https://geek-doc.cn/linux/cmd/gnu-parallel-vs-xargs-regression-logs.html>

这个实验用同一组 10 个测试脚本比较 `xargs -P4` 与 GNU `parallel -j4` 在混合回归中的行为：8 个成功用例、1 个固定以退出码 3 失败的用例、1 个被 `timeout 2s` 中断并返回 124 的用例。

## 实验内容

- 共享终端输出是否交错，以及 GNU parallel 的 `--group` 如何按作业分组输出。
- 混合批次的外层退出码：xargs 返回 123，GNU parallel 返回失败作业数 2。
- `--joblog` 如何保留每个作业的运行时长、退出码和信号字段。
- `--resume-failed` 是否只重跑失败与超时作业。
- xargs 通过 shell 重定向保存逐测试日志，parallel 通过 `--results` 生成结果目录。

## 目录结构

```text
.
├── run.sh              # 完整实验流水线，重建 stage-logs/ 与 matrix.tsv
├── verify.sh           # 机械断言，全部通过时输出 VERIFY ALL-OK
├── gen-matrix.sh       # 从 stage-logs/ 提取对照表
├── tests/              # 10 个可独立执行的测试脚本
├── stage-logs/         # 本次运行保存的原始证据
├── matrix.tsv          # 从原始日志提取的对照矩阵
└── run1.log            # 完整运行记录
```

`work/` 只保存运行期临时文件，已经被 `.gitignore` 忽略；每次执行 `run.sh` 都会重建。

## 复现方式

在带有 Bash、GNU findutils、coreutils 和 Docker 的机器上执行：

```bash
docker run --rm -v "$PWD:/work" -w /work geek-eda:ccache bash run.sh
```

如果使用普通 Ubuntu 环境，也可以先安装 GNU parallel，再直接运行：

```bash
sudo apt-get update
sudo apt-get install -y parallel
bash run.sh
```

脚本会在缺少 `parallel` 命令时尝试通过 `apt-get` 安装；使用一次性容器时，该安装不会保留到容器外。

## 本次环境

- 容器镜像：`geek-eda:ccache`
- GNU parallel：20231122
- xargs：GNU findutils 4.9.0
- Bash：5.2.21
- timeout：GNU coreutils 9.4
- 运行日期：2026-12-09

## 通过标准

`verify.sh` 会检查退出码、输出分组、joblog 行数、resume 追加块、逐测试日志串扰、超时退出码和矩阵完整性。最后一行必须为：

```text
VERIFY ALL-OK
```

本次记录中，xargs 共享终端的 marker 切换次数为 27。这个数值受进程调度影响，不同机器上可能变化；断言只要求它至少为 5，稳定可复现的是“xargs 共享输出会交错、parallel 默认按作业成组输出”这一行为。
