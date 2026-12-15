# tmpfs 与磁盘回归中间文件 IO 实验

**对应教程**：https://geek-doc.cn/tools/disk/tmpfs-vs-disk-regression-artifacts.html （上线后生效）

## 实验内容

同一组 32 个、每个 1MiB 的确定性文件分别写入容器 overlayfs 和 64MiB tmpfs，比较：

- 普通 `write + close` 与每个文件 `fdatasync` 后关闭的写入耗时；
- 写入结束后的 cgroup 内存计数、tmpfs `shmem` 占用和进程 VmHWM；
- 72 个文件的容量阴性对照：磁盘应全部成功，tmpfs 应返回 `ENOSPC`；
- 96MiB cgroup 中保留 32MiB 产物，再申请并触碰 72MiB 匿名内存时，磁盘页缓存回收与 tmpfs 不可换出页的差别。

读取阶段对每个文件计算 FNV-1a 并核对内容，`read_ms` 包含逐字节校验，不能当成纯粹的文件读取带宽。

## 目录

```text
src/artifact_writer.cpp       确定性负载、写入/同步/读取计时与 cgroup 快照
src/memory_hog.cpp            触碰匿名内存的压力进程
scripts/run_matrix.py         四种模式换序的 5 轮性能矩阵与容量对照
scripts/run_pressure_docker.py  独立容器中的内存压力对照
scripts/verify.py             校验行数、哈希、计时关系、ENOSPC 和 OOM 事件
results/raw/                  本次原始 CSV、环境信息、日志和压力记录
```

`write_ms` 从第一个文件打开前开始，到最后一个文件关闭后结束，包含其中的 `fdatasync`；
`sync_ms` 是这些 `fdatasync` 调用的累计时间，是 `write_ms` 的子集。
`peak_delta_mib` 是轮询到的 `memory.current` 峰值相对本轮开始前的差值，采样间隔约 1ms，
不是硬件级精确峰值。`after_write_*` 是所有文件写完并关闭后的单点 cgroup 快照。

## 快速复核已随包数据

需要 Python 3，不需要重新编译：

```bash
python3 scripts/verify.py --results results/raw
```

## 完整重跑

需要 Linux、C++17 编译器、Python 3 和 cgroup v2 的 `memory.current` 读取权限。
在本目录执行：

```bash
make
python3 scripts/run_matrix.py --results results/reproduced
python3 scripts/verify.py --results results/reproduced
```

默认磁盘目录是 `/tmp/tmpfs-artifact-io/disk`，tmpfs 目录是
`/dev/shm/tmpfs-artifact-io/tmpfs`。磁盘组在本次环境中是 Docker Desktop 的 overlayfs，
不是宿主机 SSD 的直接裸盘测试。

默认容量对照会写 72MiB，因此 tmpfs 必须约为 64MiB。如果本机 `/dev/shm` 更大，可以用
`--capacity-files` 指定一个超过其可用容量、同时磁盘又放得下的文件数；也可以显式挂载
一个 64MiB tmpfs 并通过 `--tmpfs-root` 指向它。脚本会拒绝把 tmpfs 根目录用于磁盘对照组。

使用 Docker Desktop 时，可以直接复现相同的容量与 cgroup 配置：

```bash
docker run --rm \
  --shm-size=64m --memory=512m --memory-swap=512m \
  --cgroupns=private \
  -v "$PWD:/work" -w /work ubuntu:24.04 bash -lc '
    apt-get update &&
    DEBIAN_FRONTEND=noninteractive apt-get install -y g++ python3 make &&
    make &&
    python3 scripts/run_matrix.py --results results/reproduced &&
    python3 scripts/verify.py --results results/reproduced
  '
```

结果目录必须为空或不存在，避免覆盖已有记录。临时产物每轮删除；不要把 `results/`
放到待测试的 artifact 目录中。

## 内存压力对照

在安装了 Docker 的主机上另开终端，使用一个含 `g++` 和 `sleep` 的 Linux 镜像，例如
`gcc:13`，也可以替换成本地已有镜像：

```bash
python3 scripts/run_pressure_docker.py \
  --results results/reproduced/pressure \
  --image gcc:13 --rounds 3
python3 scripts/verify.py --results results/reproduced
```

脚本先在仓库 `build/` 中编译两个 Linux 可执行文件，再为每一轮启动独立的 96MiB 容器，
避免在内存限制内编译干扰结果。每轮写入并保留 32 个 1MiB 文件，然后运行 72MiB 内存压力
进程。`--memory-swap` 记录的是内存与 swap 的总量；它与 `--memory` 都为 96m 时表示不提供
swap。该结果依赖内核回收策略、swap 配置和容器运行时；若目标环境允许 swap、内存上限不同
或镜像后台进程占用不同，OOM 分类可能变化，应同时保留 `memory.events` 和实际配置，不能把
本次结果当成所有 Linux 主机的固定比例。

## 解释边界

- `fdatasync` 对照用于观察块设备写入延迟；tmpfs 上的同名调用不提供跨重启或断电持久化。
- 实验没有模拟远端对象存储、NFS、对象存储归档、多进程并发写、大波形或真实仿真器的
  非连续写入。
- 32MiB 工作集小于 64MiB tmpfs 容量；更大的工作集、小文件元数据开销和内存压力需要另测。
- 磁盘写后页缓存同样计入 cgroup，因此写入阶段的 `memory.current` 峰值可能与 tmpfs 接近。
  两者的关键差别是页缓存可回收，而仍需保留的 tmpfs 页面在无 swap 时不能按普通文件缓存
  的方式丢弃。
- 本次只验证同机重新读取的内容一致性，不验证崩溃、主机掉电或磁盘故障后的恢复。
