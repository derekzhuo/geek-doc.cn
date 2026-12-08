# ccache 未命中归因与本地缓存 IO 压力实测（ccache-local-cache-io-latency）

**对应教程**：<https://geek-doc.cn/concepts/cpp-perf/ccache-local-cache-io-latency.html>

回归构建变慢时，`ccache` 未命中可能来自两类完全不同的原因：缓存里确实没有对应输入（冷缓存或源码变化），或者命中了缓存但本地存储读取被其他 IO 拖慢。本实验用同一个 8 翻译单元 C++ 工程，把两种原因拆成可复现的五个场景，全部在临时目录中运行，不污染宿主缓存。

## 工程与场景

- `src/`：8 个独立翻译单元（`mod0.cpp`–`mod7.cpp`）加公共头 `calc.hpp` 与 `main.cpp`，每个翻译单元都经过 `ccache g++` 编译，链接步骤直接走 `g++`，因此每场恰好 8 次可缓存调用。
- `prefill`：空缓存首次构建，预期 8 次未命中，建立缓存。
- `hot`：源码不变重建，预期 8 次命中。
- `cold`：`ccache -C` 清空缓存后重建，预期 8 次未命中——与 `prefill` 对照证明“冷”的是 ccache 存储，源码页仍可能留在内核页缓存。
- `changed`：只向 `mod3.cpp` 追加一个经过预处理的新函数，预期 7 次命中、1 次未命中，证明未命中数随实际变化的翻译单元走。
- `pressure`：缓存保持热态，后台 `pressure_reader` 对 256 MiB 文件每轮先 `posix_fadvise(DONTNEED)` 丢弃页缓存再整文件重读，制造持续块设备读压力；预期仍是 8 次命中，但耗时被 IO 拉长。

## 测量口径

- 命中/未命中来自每场清零后重新采集的 `ccache -s`（`Cacheable calls`、`Hits`、`Misses`），完整快照保存在运行时生成的 `run-evidence/logs/`。
- 块设备指标由 `sampler.sh` 每 0.1 秒对 `/proc/diskstats` 全设备扇区读/写字段求和取增量，记录每场窗口内的最大增量；这是系统级口径，整盘行与分区行对同一笔 I/O 重复计数，容器内也没有独立块设备隔离，只用于证明压力场景确实存在真实块读流量，不做绝对值跨机比较。
- 毫秒耗时随宿主机负载波动，`verify.sh` 只校验它为正整数，不做场景间大小断言；跨运行稳定的契约是命中/未命中计数、校验和一致性与压力场景的块读流量。
- 五个场景编译出的程序输出同一校验和，证明命中与未命中路径产出的目标文件语义一致。

## 一次实测快照

| 场景 | 可缓存调用 | 命中 | 未命中 | 当次毫秒 | 读扇区峰值/0.1s | 写扇区峰值/0.1s |
|---|---:|---:|---:|---:|---:|---:|
| prefill | 8 | 0 | 8 | 636 | 0 | 336 |
| hot | 8 | 8 | 0 | 366 | 0 | 128 |
| cold | 8 | 0 | 8 | 670 | 0 | 480 |
| changed | 8 | 7 | 1 | 605 | 0 | 224 |
| pressure | 8 | 8 | 0 | 1042 | 978,944 | 1,048,576 |

## 复现

```bash
docker run --rm -v "$PWD":/work -w /work geek-eda:ccache \
  bash experiments/ccache-local-cache-io-latency/verify.sh
```

`verify.sh` 在临时副本中重跑实验，不覆盖仓库中的 `matrix.tsv`，共 38 项断言：五场可缓存调用数、命中/未命中计数、毫秒为正、扇区增量非负、压力场块读流量大于零、五场二进制校验和一致、统计快照与采样文件齐全，最后打印 `VERIFY ALL-OK`。宿主机具备 ccache、g++ 与 Linux `/proc` 文件系统时也可执行 `make verify`。
