# GS-004：RISC-V 裸机启动与受控退出

对应教程：https://geek-doc.cn/soc-qemu/geek-soc-bare-metal-first-exit.html

在 GS-003 的 `geek_soc64`（单核 RV64 + 128 MiB RAM + 4 KiB 启动 ROM）上加入 SiFive Test Finisher，使最小裸机镜像能从 `_start` 执行到写 magic 退出码并让 QEMU 受控退出。

## 地址布局

| 区域 | 起始地址 | 说明 |
|---|---:|---|
| 启动 ROM | `0x1000` | `riscv_setup_rom_reset_vec()` 写入复位跳转 |
| SiFive Test Finisher | `0x100000` | 写 `(code << 16) \| status` 触发关机 |
| RAM 基线 | `0x80000000` | 固件加载与执行地址（VMA = LMA） |
| qtest 标记 | `0x80010000` | 24 字节：magic、exit_code、status |

`FINISHER_PASS = 0x5555`，`FINISHER_FAIL = 0x3333`。写 `0x00425555` 时 QEMU 退出码为 66；写 `0x00033333` 时退出码为 3。

## 文件

- `gs004-sifive-test.patch`：基于 GS-003 `hw/riscv/geek_soc.c` 的增量补丁，仅加 `#include`、地址宏和 `sifive_test_create()`。
- `firmware/start.S`：不依赖栈、UART、中断或 FDT 的最小裸机程序；先写 RAM 标记，短暂停顿后写 finisher。
- `firmware/link.ld`：显式 `VMA_BASE` / `LMA_BASE` 符号，运行镜像两者同为 `0x80000000`。
- `firmware/link-separated.ld`：教学对照，VMA=`0x80000000` / LMA=`0x1000`，说明执行地址与加载地址的区别（非可启动镜像）。
- `Makefile`：可覆盖 `EXIT_CODE`、`FINISH_STATUS`、`SETTLE_ITERS`、`VMA_BASE`、`LMA_BASE`。
- `qtest_exit.py`：QMP `cont` 启动 CPU，qtest 读 RAM 标记，最后断言 QEMU 进程退出码。
- `run.sh`：依次跑 pass(code=66) 与 fail(code=3) 两个用例。
- `results/red-before-patch.log`：补丁前红测——固件写完标记但 QEMU 不关机。
- `results/build-green.log`：打补丁后增量构建记录。
- `results/green-pass.log`：pass 用例，退出码 66。
- `results/green-fail.log`：fail 阴性对照，退出码 3。
- `results/vma-lma.log`：VMA/LMA 分离的 `readelf` 与 `objdump` 实录。

## 复现

先按 GS-001/GS-002/GS-003 准备 QEMU 11.1.2 源码树并应用前序补丁，再执行：

```bash
patch -p1 < /path/to/gs004-sifive-test.patch
ninja -C build -j4 qemu-system-riscv64
QEMU=/path/to/build/qemu-system-riscv64 bash run.sh
```

红测可反向应用本补丁重建后重跑 `qtest_exit.py`；预期报 `GS004_EXIT_FAIL QEMU did not shut down after finisher write`。

## 实测环境

- 宿主：macOS / x86_64；QEMU 11.1.2；GNU RISC-V Binutils 2.47.20260726；Python 3，仅标准库。
- 固件 stdlib 省略，纯汇编；`?t=` 交互演示只用于教学示意，不替代上述实测。
