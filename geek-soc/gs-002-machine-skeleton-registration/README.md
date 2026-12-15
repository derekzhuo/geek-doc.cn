# GS-002：geek_soc64 空机器骨架

对应教程：https://geek-doc.cn/soc-qemu/geek-soc-machine-skeleton-registration.html

这个实验包在固定的 QEMU 11.1.2 源码上注册 `geek_soc64` 机器。它只验证 QOM 类型注册、机器类初始化函数和 qtest/QMP 控制通道，不创建 CPU、RAM、ROM、总线或串口；这些内容留给后续实验。

## 文件

- `gs002-machine-skeleton.patch`：可在 QEMU 11.1.2 源码树根目录用 `patch -p1` 应用的最小补丁。
- `qtest_smoke.py`：无第三方 Python 依赖的断言脚本，检查版本、`-machine help`、qtest `endianness`、QMP `query-machines` 和 QMP `quit` 后的退出码。
- `run.sh`：对 `qtest_smoke.py` 的薄封装；可用 `QEMU` 环境变量指定模拟器。
- `results/red-unregistered.log`：未打补丁时的真实失败记录，退出码 1。
- `results/build-kconfig-error.log`：首次给 Kconfig `bool` 写提示串导致的真实配置错误。
- `results/kconfig-parser-detail.log`：Meson 详细日志中的解析器异常位置。
- `results/build-success.log`：按 QEMU 现有 Kconfig 写法修正后的增量构建记录，退出码 0。
- `results/green-qtest.log`：补丁构建后的完整通过记录，退出码 0。

## 应用与构建

先准备 QEMU 11.1.2 和只包含 `riscv64-softmmu` 的 `build/` 目录。开发环境的准备方式见 GS-001 实验包。

```bash
cd qemu-11.1.2
patch -p1 < /path/to/gs002-machine-skeleton.patch
ninja -C build -j4 qemu-system-riscv64
```

补丁只修改两个构建文件并新增 `hw/riscv/geek_soc.c`：

- `hw/riscv/Kconfig`：增加 `CONFIG_GEEK_SOC`，在 RV64 构建中默认开启。
- `hw/riscv/meson.build`：把 `geek_soc.c` 接入 RISC-V 目标。
- `hw/riscv/geek_soc.c`：定义 `GeekSocMachineState`、`MachineClass::init` 和 `TypeInfo`，通过 `type_register_static` 与 `type_init` 注册。

## 运行断言

```bash
QEMU=/path/to/qemu-11.1.2/build/qemu-system-riscv64 bash run.sh
```

也可以直接运行：

```bash
python3 qtest_smoke.py --qemu /path/to/qemu-system-riscv64
```

成功时会依次看到：

```text
[PASS] help: geek_soc64           geek-soc64 minimal empty machine
[qtest] OK little
[PASS] QMP query-machines contains geek_soc64
[exit] qemu rc=0
GS002_QTEST_PASS machine=geek_soc64 version=11.1.2
```

脚本不会把“串口没有输出”当成成功。qtest 必须返回 `OK little`，QMP 必须能枚举到机器，最后还要正常响应 `quit` 并以 0 退出。

## 红测复现

红测必须在未应用补丁的 QEMU 11.1.2 构建上运行。可以使用另一份干净构建，或在确认没有未保存改动后反向应用补丁并重新构建：

```bash
cd qemu-11.1.2
patch -R -p1 < /path/to/gs002-machine-skeleton.patch
ninja -C build -j4 qemu-system-riscv64
python3 /path/to/qtest_smoke.py --qemu build/qemu-system-riscv64
```

此时脚本退出码为 1，日志包含：

```text
[FAIL] geek_soc64 is absent from -machine help
qemu-system-riscv64: unsupported machine type: "geek_soc64"
```

重新应用补丁并增量构建即可恢复绿测。不要把红测脚本的预期失败包装成退出码 0；保存的原始退出码用于区分“未注册”和“注册后通过”。

## 本次实测环境

- 日期：2026-12-16
- 宿主：macOS 26.5.2 / x86_64
- QEMU：11.1.2，Apple clang 21.0.0，meson 1.12.1，ninja 1.13.2
- Python：3.15.2（仅使用标准库）
- 未注册基线：`red_exit_code=1`
- 修正 Kconfig 后增量构建：`build_exit_code=0`
- 注册后 qtest/QMP：`green_exit_code=0`

日志中的临时 socket 路径由操作系统随机生成，不参与断言；复现时路径不同是正常现象。公开日志把本机主目录统一写作 `$HOME`、把临时根目录统一写作 `/tmp`，命令、诊断和退出码保持不变。
