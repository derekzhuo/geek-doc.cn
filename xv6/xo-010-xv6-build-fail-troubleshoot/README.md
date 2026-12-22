# xv6 编译失败排查三组对照实验

**对应教程**：https://geek-doc.cn/xv6/beginner/xv6-build-fail-troubleshoot.html

这份实验包把 xv6 构建与启动中最常见的三类报错集中复现，每一类都给出「失败现象 → 根因 → 修复复跑」的原始命令输出。

## 环境基线

- 镜像：`geek-eda:xv6`
- 交叉编译器：`riscv64-unknown-elf-gcc` 13.2.0
- QEMU：8.2.2（`qemu-system-riscv64`）
- xv6 源码：`xv6-src/` 为提交 `fa2ddcb7ca87a77af579380a6eafd5aff163b44f` 的干净源码副本
- 启动参数：`-machine virt -bios none -kernel kernel/kernel -m 128M -smp 1 -nographic -global virtio-mmio.force-legacy=false`，配合 `fs.img` 的 `virtio-blk-device`

## 复现方式

在容器里挂载本目录后执行 `run.sh`，测试结果会覆盖写入 `results/`：

```bash
docker run --rm -v "$PWD":/exp geek-eda:xv6 bash /exp/run.sh
```

脚本每次都从 `xv6-src/` 复制一份干净工作树到 `/work/xo-010-xv6`，所有失败注入都不改动源码副本。

## 三组对照与日志索引

| 类别 | 失败注入 | 原始输出 | 修复复跑 |
|---|---|---|---|
| 基线 | 干净构建并进入 shell | `results/run0-baseline.log`、`results/run0-boot.log` | — |
| 工具链缺失 | 精简 `PATH` 去掉 riscv 交叉工具链；显式 `TOOLPREFIX` 复测 | `results/fail-path.log` | `results/fix-path.log` |
| ABI / C 标准不匹配 | `CFLAGS` 改 `-march=rv32g -mabi=ilp32`；链接 32 位目标文件；改 `-std=c99` | `results/fail-abi.log`、`results/fail-cstd.log` | `results/fix-abi.log` |
| QEMU 选项变更 | `-machine none`；旧式 `-drive file=fs.img,if=virtio` | `results/fail-qemu.log` | `results/fix-qemu.log` |

每条日志首行以 `$ ` 记录对应命令，末行以 `[exit=N]` 记录退出码，便于与教程中的报错片段逐条对照。
