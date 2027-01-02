# GS-005：MemoryRegion 地址映射与 MMIO 窗口建模

对应教程：https://geek-doc.cn/soc-qemu/geek-soc-memory-map-mmio.html

在 GS-004 的 `geek_soc64`（单核 RV64 + 128 MiB RAM + 4 KiB 启动 ROM + SiFive Test Finisher）上，把散装的地址映射收敛为显式的 MMIO 窗口容器：64 KiB 窗口铺 `unimplemented-device` 填底层，finisher 以优先级 1 映射在窗口槽 0 上。映射语义用 `info mtree` 结构断言 + `-d unimp` 访问行为断言双重验证。

## M2 地址映射定稿

| 区域 | 起始地址 | 大小 | 语义 |
|---|---|---:|---|
| 保留（未映射） | `0x00000000` | 4 KiB | qtest 读得 0，CPU 访问静默丢弃 |
| 启动 ROM | `0x00001000` | 4 KiB | 复位向量 `auipc t0, 0`（读值 `0x297`） |
| MMIO 窗口 | `0x00100000` | 64 KiB | 填底层读 0/写丢弃并记 `LOG_UNIMP` |
| └ SiFive Test Finisher | `0x00100000` | 4 KiB | prio 1 盖在填底层上，写 magic 触发关机 |
| 未映射对照 | `0x20000000` | — | 无设备、无日志 |
| RAM | `0x80000000` | 128 MiB | `0x80000000`–`0x87ffffff`，结束地址外未映射 |

## 文件

- `gs005-mmio-window.patch`：基于 GS-004 `hw/riscv/geek_soc.c` 的增量补丁，加 `mmio_window` 容器、`unimplemented-device` 填底层与 prio 1 finisher 映射。
- `qtest_memmap.py`：结构断言（QMP `human-monitor-command` 跑 `info mtree`）+ 行为断言（qtest 逐区域读写、`-d unimp` 区分已映射未实现与未映射）。
- `run.sh`：`red`（补丁前必须 FAIL）/ `green`（补丁后必须 PASS，并回放 GS-004 退出码测试）。
- `results/red-before-patch.log`：补丁前红测——`mmio-window` 在 mtree 中不存在。
- `results/green-after-patch.log`：补丁后绿测——mtree 结构 + 逐区域读写 + unimp 日志全过。
- `results/gs004-regression.log`：finisher 重新接线后 GS-004 退出码 66 回放通过。

## 复现

先按 GS-001～GS-004 准备 QEMU 11.1.2 源码树与补丁，然后：

```bash
patch -p1 < /path/to/gs005-mmio-window.patch
ninja -C build qemu-system-riscv64
QEMU=/path/to/build/qemu-system-riscv64 bash run.sh green
```

红测可反向应用本补丁重建后执行 `QEMU=... bash run.sh red`；预期报
`GS005_MAP_FAIL info mtree shows geek-soc64.mmio-window`。

## 实测环境

- 宿主：macOS / x86_64；QEMU 11.1.2；Python 3，仅标准库。
- qtest 对未映射地址读返回 0（非 0xff），未映射与 unimplemented-device 在读值上不可区分；本包用 `-d unimp` 日志与 mtree 结构区分两者。
