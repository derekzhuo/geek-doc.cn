# GS-010 · geek-soc64 首个自研 QOM 外设：geek-gpio

配套站点文章：`/soc-qemu/geek-soc-custom-gpio-qom.md`（M4 v0.5 首个自研外设）。

本目录在 GS-009 及之前补丁的 QEMU 11.1.2 源码树上叠加 `gs010-custom-gpio-qom.patch`，新增 `TYPE_GEEK_GPIO`（`geek-gpio`）QOM 设备，用 qtest 完成全寄存器红→绿遍历、PLIC 2 号线联动与 QMP 复位状态断言。

## 目录结构

| 路径 | 说明 |
|---|---|
| `gs010-custom-gpio-qom.patch` | QEMU 机器侧补丁：`hw/gpio/geek_gpio.c`、`include/hw/gpio/geek_gpio.h`、`hw/gpio/meson.build`、`hw/riscv/geek_soc.c` |
| `run_gpio.py` | qtest + QMP 驱动脚本，`--mode red\|green\|boundary\|all` |
| `results/red.log` | 红测：GS-009 QEMU 上 5 个寄存器读回恒 0，`-d unimp` 15 行，`GS010_GPIO_FAIL no_device` / `GS010_GPIO_RED_OK` |
| `results/green.log` | 绿测：43/43 断言通过、`unimp=0`、`GS010_GPIO_PASS` / `GS010_GPIO_GREEN_OK`、exit 66 |
| `results/boundary.log` | 边界证据：非法偏移、高位被忽略、qtest 1 字节访问与 `.valid` 的关系 |
| `results/run1.log` | 红 + 绿 + 边界合并摘录（站点 termshot 引用） |

## QOM 类型关系与生命周期

```text
TYPE_OBJECT
  └── TYPE_DEVICE (DeviceState)
        └── TYPE_SYS_BUS_DEVICE (SysBusDevice)
              └── TYPE_GEEK_GPIO ("geek-gpio", GeekGpioState)
```

- `class_init`：`dc->realize = geek_gpio_realize`、`device_class_set_legacy_reset(dc, geek_gpio_reset)`、`dc->vmsd = &vmstate_geek_gpio`。
- `instance_init`：`object_new()` 时把 `dir/data/pin_in/pending` 置 0、`mask` 置 0xff，保证对象创建即处于确定状态。
- `realize`：调用 `memory_region_init_io()` 建立 4 KiB 的 `geek-gpio` MMIO 区、`sysbus_init_mmio()` 导出 0 号区、`sysbus_init_irq()` 导出 1 根中断输出线、`qdev_init_gpio_in(..., 8)` 暴露 8 根外部引脚输入。
- `reset`：恢复全部寄存器默认值并拉低 IRQ；由 `qdev_realize()` 首次实现时自动触发，也由 `QMP system_reset` 触发。
- `vmstate`：登记 `dir/data/pin_in/mask/pending` 五个 uint32 字段；本卡未做跨机迁移实测。

`geek_soc.c` 的 `geek_soc_machine_init()` 中：`qdev_new(TYPE_GEEK_GPIO)` → `sysbus_realize_and_unref()` → `memory_region_add_subregion_overlap(&s->mmio_window, 0xe000, mr, 2)` → `sysbus_connect_irq(..., qdev_get_gpio_in(DEVICE(plic), 2))`。

## 64 KiB MMIO 窗口地址表

基址 `0x100000`，窗口 `0x100000..0x10ffff`；同一窗口内按优先级（priority）遮挡，数值越大越优先。

| 窗口偏移 | 绝对地址 | 占用设备 | 优先级 | 说明 |
|---|---|---|---|---|
| `0x0000..0x0fff` | `0x100000..0x100fff` | SiFive Test Finisher | 1 | 写 `0x00425555` 触发 QEMU 退出码 66 |
| `0x1000..0x1fff` | `0x101000..0x101fff` | 16550A UART | 1 | `-serial` 提供时创建 |
| `0x2000..0x9fff` | `0x102000..0x109fff` | ACLINT MTIMER | 1 | `mtimecmp=0x102000`、`mtime=0x109ff8` |
| `0xa000..0xbfff` | `0x10a000..0x10bfff` | SiFive PLIC | 1 | `priority[2]=0x10a008`、`enable_M=0x10a020`、`pending=0x10a010`、`claim/complete_M=0x10b004` |
| `0xc000..0xffff` | `0x10c000..0x10ffff` | ACLINT MSWI | 1 | 声明 16 KiB，但仅实现 `msip` 于 `+0x0`（`0x10c000`，4 字节） |
| `0xe000..0xefff` | `0x10e000..0x10efff` | **geek-gpio** | **2** | 覆盖 MSWI 未实现尾部；qtest 验证 `0x10c000` 不受影响 |

选 `0xe000` 而非扩展窗口的原因：GS-005 已把 64 KiB 窗口写进内存地图与回归断言，MSWI 虽声明 16 KiB 却仅使用 `msip+0x0`，因此以 priority 2 盖住它的未实现尾部既不用挪旧地址、也不改窗口尺寸。红测访问 `0x10e000` 时落进 MSWI 的 `invalid read/write` 分支，`-d unimp` 打出 `aclint-swi: invalid ...` 而不是 `unimplemented device`（详见日志）。

## geek-gpio 寄存器表

基址 `0x10e000`，32 位小端 MMIO；`MemoryRegionOps` 的 `impl` 与 `valid` 均限定 `min_access_size = max_access_size = 4`，仅 bits `[7:0]` 有效，对应 8 路 GPIO。

| 偏移 | 名称 | 读写属性 | 复位值 | 语义与副作用 |
|---|---|---|---|---|
| `0x00` | `DIR` | RW | `0x00` | bit[n]=1 输出、0 输入；全 0 即复位后全部为输入 |
| `0x04` | `DATA` | RW | `0x00` | 写：置输出锁存 `data = value & 0xff`；读：返回 `(data & dir) \| (pin_in & ~dir)`，输出位读回锁存值，输入位读回外部引脚电平 |
| `0x08` | `PIN` | RW | `0x00` | 外部输入引脚电平（qtest 注入模型；真实设备也可经 `qdev_init_gpio_in` 驱动）；写入时计算 `changed = (new ^ old) & ~dir`，仅输入方向且未被 `MASK` 屏蔽的变化位进入 `PENDING` 并更新 IRQ 输出线 |
| `0x0c` | `MASK` | RW | `0xff` | 输入变化中断屏蔽位，1=屏蔽、0=放行；复位全屏蔽；写入后按 `pending & ~mask` 重算 IRQ 线 |
| `0x10` | `PENDING` | RO / W1C | `0x00` | 输入变化挂起位，粘滞保持；写 1 清对应位、写 0 不变；清完可能拉低 IRQ 线 |

IRQ 输出接 PLIC 2 号输入（需软件配 `priority[2] > 0` 与 `enable_M` 位 2 才能 claim 到 2）。注意 PLIC 的 `pending` 是电平锁存的：GPIO 拉低 IRQ 线不会自动清 PLIC pending，仍需读 `claim`（`0x10b004`）并写 `complete(2)`，与 GS-008 的中断协议一致。

## 红绿判据与实测数值

| 轮次 | QEMU 二进制 | 关键数值 | 判据 |
|---|---|---|---|
| 红 | 只含 GS-009 及之前补丁 | 5 个寄存器读写后全 0，`PLIC pending=0x0`，`-d unimp` 15 行 `aclint-swi: invalid read/write: 00002000..00002010`，exit 66 | `GS010_GPIO_FAIL no_device`、`GS010_GPIO_RED_OK` |
| 绿 | 叠加本补丁 | `DIR` 6 种模式全通过；`DATA` 4 组组合（`0x0a/0xa0/0xac/0x3c/0xfc`）；`MASK=0xff` 时 `PENDING=0x0`、`MASK=0x00` 时 `PENDING=0xff` 且 `PLIC pending=0x4`、claim=2；W1C 0x0f→0xf0、0xf0→0x0；QMP `system_reset` 后 `DIR=0 DATA=0 PIN=0 MASK=0xff PENDING=0`；43/43 断言、`unimp=0`、exit 66 | `GS010_GPIO_PASS`、`GS010_GPIO_GREEN_OK` |
| 边界 | 同绿 | `0x10e100` 读写返回 0 并打出 `invalid read/write offset 100`；`writel DIR 0x1ff` 高位被忽略，`DIR=0xff`；`readb/writeb` 在 qtest 下仍返回 OK（见下） | `GS010_GPIO_BOUNDARY_OK` |

## 复跑

前置：QEMU 11.1.2 源码树已应用 GS-002～GS-009 补丁。红测用**未叠加本补丁**的 `qemu-system-riscv64`，绿测/边界用应用 `gs010-custom-gpio-qom.patch` 后重新 `ninja -C build qemu-system-riscv64` 的二进制。

```sh
# 红测（指向 GS-009 QEMU）
python3 run_gpio.py --qemu "$QEMU_RED" --mode red

# 打补丁并重编译
patch -p1 < gs010-custom-gpio-qom.patch
ninja -C build qemu-system-riscv64

# 绿测与边界
python3 run_gpio.py --qemu "$QEMU_GREEN" --mode green
python3 run_gpio.py --qemu "$QEMU_GREEN" --mode boundary
```

脚本把 QEMU 绝对路径与临时目录替换为 `$QEMU` / `$TMP`，日志中不出现真实路径、用户名或主机名。

## 已知边界

- 只覆盖 8 路 GPIO、32 位单次访问与功能模型；不含真实引脚电气特性、去抖、上下拉、复用功能（IOF）或输出短路检测。
- `qdev_init_gpio_in` 已注册 8 根外部引脚输入回调，但本卡没有接真实上游设备；qtest 通过 `PIN` 寄存器注入输入电平。
- `vmstate` 字段已登记，但未做跨机迁移实测。
- **qtest 访问长度陷阱**：`MemoryRegionOps.valid` 由 CPU 访存路径的 `memory_region_access_valid()` 检查，而 qtest 的 `readb`/`writeb` 直接走 `address_space_read/write`，会绕过该校验（实测 `readb 0x10e000` 仍返回 OK 0）。要验证 4 字节访问约束得从 TCG CPU 执行 `lb`/`sb` 或检查 `LOG_INVALID_MEM`，不能拿 qtest 的 1 字节访问当证据。
- `QMP system_reset` 会复位整台机器（含 PLIC/MSWI），本卡只断言 geek-gpio 自身寄存器恢复默认且 `msip` 未串扰；单设备级 reset 注入留待后续测试卡。
