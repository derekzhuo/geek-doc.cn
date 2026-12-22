# A/B OTA 断电与回滚实验

**对应教程**：https://geek-doc.cn/firmware/intermediate/firmware-ota-ab-power-loss.html

这个实验在 QEMU 的 Cortex-M3 模型上运行一个裸机启动器，用两份槽位、双份元数据记录和 CRC 校验演示 OTA 断电后的选槽、首次启动确认、尝试计数与回滚。主机程序会在指定阶段结束后直接结束 QEMU，再启动一个全新的 QEMU 进程，因此后续启动必须重新读取持久化存储中的状态。

## 环境与依赖

- `arm-none-eabi-gcc`
- `arm-none-eabi-objdump`
- `arm-none-eabi-size`
- `qemu-system-arm`，模型为 `lm3s6965evb`
- Python 3，只使用标准库

实测版本为 Arm GNU Toolchain 16.2.0、QEMU 11.1.2、Python 3.15.2。不同版本的编译产物大小和串口时序可能略有差异，但状态转换与启动结果应保持一致。

## 运行

```bash
./run.sh
```

脚本会构建固件、生成确定性的 OTA 包，依次运行全部场景，并把汇总写入：

- `results/run1.log`：一次完整运行的原始输出
- `results/summary.json`：每次启动的结构化观察结果
- `results/summary.csv`：场景汇总
- `results/scenarios/<name>.log`：每个场景的主机动作与 UART 输出

如果 QEMU 不在 `PATH` 中，可以通过 `QEMU_BIN` 指定可执行文件：

```bash
QEMU_BIN=/path/to/qemu-system-arm ./run.sh
```

每个场景都使用独立的临时工作目录和 `storage.bin`，不会复用前一个场景的升级状态。临时目录在运行结束后删除。

## 存储布局

固件通过 semihosting 读写主机文件 `storage.bin`，用它模拟掉电后仍保留的槽区和元数据。

| 偏移 | 大小 | 用途 |
|---|---:|---|
| `0x000` | `0x100` | 元数据记录 0，实际记录 92 字节 |
| `0x100` | `0x100` | 元数据记录 1，实际记录 92 字节 |
| `0x400` | `0x800` | A 槽 |
| `0x1400` | `0x800` | B 槽 |

镜像长度为 256 字节，其中前 32 字节是镜像头；OTA 包另有 32 字节包头。A 槽初始为已确认的 v1（build 101），B 槽升级为 v2（build 202）。两个镜像的 CRC32 分别为：

- A：`0xbe26b004`
- B：`0x051a1423`

元数据记录包含序号、`active`、`pending`、最大尝试次数，以及两个槽各自的状态、版本、长度、CRC 和尝试次数。提交时序号加一，并按序号交替写入记录 0 和记录 1。启动器选择 CRC 有效且序号最大的记录。

## 升级与启动规则

B 槽依次经过以下状态：

```text
WRITING -> READY -> PENDING -> CONFIRMED
                     |
                     +-> INVALID（校验失败或尝试次数耗尽）
```

- `WRITING`：数据可能只写了一部分，不能作为启动候选。
- `READY`：镜像头和 CRC 已验证，但 `active` 仍为 A，`pending` 为空，因此下次仍启动 A。
- `PENDING`：切换提交已经完成，B 可以进行首次试运行，但尚未获得确认。
- `CONFIRMED`：应用自检通过并收到确认，`active` 改为 B，`pending` 清空。
- `INVALID`：该槽不再作为升级候选；启动器回到另一个已确认且校验通过的槽。

每次尝试 B 之前，启动器先把尝试次数加一并提交。达到 2 次仍未确认时，不再进入 B，而是验证并启动 A，同时把 B 标记为 `INVALID`。

## 场景与实测结果

| 场景 | 断电或停止点 | B 已写入 | 新进程启动链 | 最终结果 |
|---|---|---:|---|---|
| `download-meta` | 写入 `WRITING` 后 | 0 | A | A 正常；B 为 `WRITING` |
| `erase` | 擦除 B 槽后 | 0 | A | A 正常；B 为 `WRITING` |
| `write-128` | 写完第 2 个 64 字节分块后 | 128 | A | 残缺 B 不参与启动 |
| `verify` | 完整写入并校验后 | 256 | A | B 为 `READY`，但尚未切换 |
| `switch` | 写入 `pending=B` 后 | 256 | B | B 第 1 次试运行，`attempts=1` |
| `torn-meta` | 破坏最新切换记录的 CRC 后 | 256 | A | 回退到序号 3 的完整记录，B 仍为 `READY` |
| `first-boot` | B 首次启动、尚未确认时再次断电 | 256 | B -> B | 第二次尝试前 `attempts=2` |
| `unconfirmed-twice` | B 两次启动均未确认 | 256 | B -> B -> A | 次数耗尽，回滚 A，B 为 `INVALID` |
| `confirmed` | B 确认后再次断电 | 256 | B -> B | B 已确认，后续直接启动 B |

`torn-meta` 是额外的存储损坏实验：主机在切换提交后翻转记录 1 的 CRC 字节，用来模拟最新元数据记录不完整。它不是对真实 Flash 掉电撕裂概率的测量。

## 模拟边界

这个实验验证的是启动器的状态机、提交顺序和选择逻辑，不是硬件 Flash 规格：

- semihosting 文件读写与主机关闭文件的行为，不等同于 NOR/NAND Flash 的扇区擦除、页编程和写入时间。
- `SIGKILL` 结束 QEMU 不会模拟电源电压缓慢跌落、 brownout、复位毛刺或 Flash 单元在掉电时的实际编程行为。
- 主机文件系统可能缓存写入；实验中的“提交完成”以固件完成对应 semihosting 写入和关闭调用为准，不能据此推断真实设备的掉电持久性。
- 实验没有覆盖磨损均衡、坏块、ECC、读干扰、DMA、cache、中断并发和安全启动。
- 镜像只包含可辨识的头部和填充数据，并不是可独立运行的完整应用；程序也不会真正跳转到槽内镜像执行。`APP_RUNNING` 是启动器完成选槽后打印的标记，版本号来自所选槽的镜像头，用来观察“如果由该槽启动，会选择哪个版本”。
- `B_SELFTEST result=ok` 和确认命令是简化的应用健康检查模型，不代表真实固件已经完成外设、通信和业务自检。

移植到真实设备时，需要按具体 Flash 数据手册实现擦写、对齐、ECC 与掉电保护，并用断电注入或可控电源在目标板上复测。若存在安全启动，还应由可信 boot ROM 或经过验证的启动链完成签名与版本检查；本实验不涉及绕过这些机制。
