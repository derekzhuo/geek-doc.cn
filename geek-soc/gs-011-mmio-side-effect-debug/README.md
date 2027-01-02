# GS-011 · geek-soc64 MMIO 回调副作用与 realize 报错排查

配套站点文章：`/soc-qemu/geek-soc-mmio-side-effect-debug.md`（M4 v0.5 收尾卡）。

本目录在 GS-010 的 QEMU 11.1.2 源码树（`geek-gpio` 已接入 `0x10e000`）上，补一个带读清语义的 `IRQ_STATUS` 寄存器，用 qtest 逐条验证 read/write 回调的副作用与无副作用差异；同时以独立坏补丁真实触发两类启动/访问报错：未实现 MMIO 空洞的 `-d unimp,guest_errors`，以及 QOM 属性与 `realize` 阶段的 `error_setg` 传播。

## 目录结构

| 路径 | 说明 |
|---|---|
| `gs011-mmio-side-effect-debug.patch` | 主补丁：在 `geek-gpio` 增加 `0x14 IRQ_STATUS`（RO/RTC，读后清零），同步 `reset`/`instance_init`/`vmstate`；不破坏正常机器 |
| `gs011-bad-property-realize.patch` | 独立坏补丁：新增 `init-mode` 属性并在 `geek_gpio_realize()` 注入 `error_setg(errp, ...)`；仅用于复现报错，勿上机常态使用 |
| `run_debug.py` | qtest + QMP + stderr 驱动，`--mode illegal\|bad-property\|side-effect\|all` |
| `results/illegal-access.log` | 非法访问类：7 条带行号的真实 `-d unimp,guest_errors` 记录 + 合法寄存器零报错对照 |
| `results/bad-property.log` | 坏属性 / realize 类：未知属性报错、`error_setg` 经 `error_fatal` 传播的真实 stderr + 好二进制干净启动对照 |
| `results/side-effect.log` | 绿侧副作用对照：42/42 断言通过、`guest_errors=1`（刻意写 `IRQ_STATUS` 触发的忽略日志）、exit 66 |
| `results/run1.log` | 三类用例全量合并摘录（站点 termshot 引用） |

## 补丁清单与叠加顺序

1. 基线：QEMU 11.1.2 已应用 GS-002～GS-010 补丁，`geek-gpio` 位于 `0x10e000`（DIR/DATA/PIN/MASK/PENDING），优先级 2，IRQ 接 PLIC 2 号线。
2. 主补丁（正常机器）：`patch -p1 < gs011-mmio-side-effect-debug.patch`，再 `ninja -C build qemu-system-riscv64`。
3. 坏补丁（仅报错复现）：在主补丁之上 `patch -p1 < gs011-bad-property-realize.patch`，再 `ninja -C build qemu-system-riscv64`；复现完用 `patch -p1 -R` 撤回并重编回好二进制。

## 三类用例与真实报错文本

### 1. 非法访问类（`--mode illegal`）

`-d unimp,guest_errors -D "$TMP/qemu.log"` 下逐条做访问前后日志差分，给每条日志编行号。实测 7 条：

| 行号 | 访问 | 真实日志原文 |
|---|---|---|
| L1 | `readl 0x10f000` | `aclint-swi: invalid read: 00003000` |
| L2 | `writel 0x10f000 0x5a` | `aclint-swi: invalid write: 00003000` |
| L3 | `readl 0x101000` | `geek-soc64.mmio-window-filler: unimplemented device read  (size 4, offset 0x1000)` |
| L4 | `writel 0x101000 0x5a` | `geek-soc64.mmio-window-filler: unimplemented device write (size 4, offset 0x1000, value 0x0000005a)` |
| L5 | `readl 0x10e100` | `geek-gpio: invalid read offset 100` |
| L6 | `writel 0x10e100 0x5a` | `geek-gpio: invalid write offset 100` |
| L7 | `writel 0x10e000 0x1ff` | `geek-gpio: ignored high bits in write 0x1ff` |

对照：合法 `0x10e000` 的 `DIR` 读（0x00）、写 `0x0f`、读回（0x0f）三条访问日志增量为零。越出 64 KiB 窗口的 `0x110000` 读写也返回 `OK 0x0`，但日志增量为零：它落到 `unassigned_mem_ops`，qtest 路径返回 `MEMTX_DECODE_ERROR` 且不打 `-d unimp`，**不能拿它当"已诊断为未实现设备"的证据**。

### 2. 坏属性 / realize 类（`--mode bad-property`）

好二进制同命令启动 `exit_code=0 stderr_bytes=0`。坏补丁两种真实 stderr：

```text
Unexpected error in object_property_find_err() at ../qom/object.c:1441:
qemu-system-riscv64: Property 'geek-gpio.no-such-prop' not found
qemu-bad exit_code=-6
```

```text
qemu-system-riscv64: geek-gpio: invalid init-mode 7 (expected 0..2)
qemu-bad exit_code=1
```

前一条来自 `qdev_prop_set_uint32()` 内部 `error_abort`（SIGABRT），发生在 `realize` 之前；后一条来自 `geek_gpio_realize()` 的 `error_setg(errp, ...)`，经 `sysbus_realize_and_unref(..., &error_fatal)` 一路冒泡到 `main()` 退出码 1。

### 3. 副作用建模对照（`--mode side-effect`）

`IRQ_STATUS`（偏移 `0x14`，RO/RTC（Read-to-Clear，读后清零））记录输入方向引脚的原始变化位，不受 `MASK` 门控；`PENDING` 仍是粘滞 W1C（Write-1-to-Clear，写 1 清零）并驱动 IRQ 输出线。42/42 断言、exit 66。

| 回调 / 寄存器 | 操作与前后实测值 | 副作用结论 |
|---|---|---|
| `DATA` 读 | `DIR=0x0f DATA=0x5a PIN=0x00` → 连续两次读 `0x0a, 0x0a` | 无副作用，纯组合 `(data & dir) \| (pin_in & ~dir)` |
| `DIR`/`DATA`/`PIN` | `0xf0/0xa5/0x3c` → `DATA=0xac`；`0xff/0x3c/0x3c` → `0x3c` | 方向切换改变输入引脚组合来源 |
| `PENDING` 读 | `MASK=0x00 PIN=0x00→0x55` → `0x55`，再读两次仍 `0x55, 0x55` | 读不清，粘滞；W1C `0x0f` → `0x50`，写 `0x00` → `0x50`，W1C `0x50` → `0x00` |
| `MASK` 写 | `0xff` + `PIN=0x55` → `PENDING=0x00 PLIC=0x0`；改 `0x00` + `PIN=0xaa` → `PENDING=0xff PLIC=0x4`；`0x0f` + `PIN=0x55` → `PENDING=0xf0 PLIC=0x4` | 写 `MASK` 立即按 `pending & ~mask` 重算 IRQ 输出线，影响后续中断断言 |
| `PENDING` W1C 后的 PLIC | W1C 清到 `0x00` 后 `PLIC pending` 仍 `0x4`，`claim` 得 `0x2`，写 `complete(2)` | GPIO IRQ 拉低不自动清 PLIC 电平锁存 |
| `IRQ_STATUS` 读（RTC） | `PIN=0x00→0x55` 后读 `0x55`，紧接再读 `0x00`；`PIN=0xff` 后读 `0xff` | 读动作本身清零，典型有副作用读 |
| `IRQ_STATUS` 写 | `writel IRQ_STATUS 0x00` → 再读 `0x00`，并打 `geek-gpio: IRQ_STATUS is read-to-clear, write ignored` | 写被忽略并记 `LOG_GUEST_ERROR` |
| `QMP system_reset` | `DIR/DATA/PIN/PENDING/IRQ_STATUS=0x00 MASK=0xff PLIC=0x0 msip=0x0` | 新增字段已进 `reset` 与 `vmstate` |

## 排错方法论：现象 → 日志定位 → 根因 → 修复

| 类别 | 现象 | 日志定位 | 根因 | 修复 / 规避 |
|---|---|---|---|---|
| 非法访问 | 写 `0x10f000` 像成功但值不生效 | `aclint-swi: invalid write: 00003000`（L2） | 落在 MSWI 声明 16 KiB 但只实现 `msip+0x0` 的空洞 | 查 `info mtree` 与设备声明尺寸；无效偏移按 `LOG_GUEST_ERROR` 明确记账 |
| 非法访问 | `0x101000` 读写无效 | `geek-soc64.mmio-window-filler: unimplemented device ...`（L3/L4） | 16550 未提供 `-serial` 时，窗口槽位回落到 priority 0 填底层 | 确认 `-serial` 或正确映射；填底层来自 `TYPE_UNIMPLEMENTED_DEVICE` |
| 非法访问 | `0x10e100` 读写返回 0 | `geek-gpio: invalid read/write offset 100`（L5/L6） | 落在 4 KiB 设备 aperture 但没有寄存器译码分支 | 核对寄存器偏移表与 `switch (offset)` 的 `default` 分支 |
| 非法访问 | `DIR` 写 `0x1ff` 读回 `0xff` | `geek-gpio: ignored high bits in write 0x1ff`（L7） | 仅实现 bits[7:0]，高位被 `& 0xff` 丢弃 | 高位应记 `LOG_GUEST_ERROR` 而不静默截断 |
| 非法访问 | `0x110000` 读写返回 0、无日志 | 0 条 `-d unimp,guest_errors` | 越出 64 KiB 窗口，`unassigned_mem_ops` 返回 `MEMTX_DECODE_ERROR` | 从地址范围/disassembly 定位，不要只盯 `-d unimp` |
| 坏属性 | 启动即 SIGABRT | `object_property_find_err() at ../qom/object.c:1441` + `Property 'geek-gpio.no-such-prop' not found` | `qdev_prop_set_*` 名字未通过 `DEFINE_PROP_*` 注册 | 属性名与类型一一对齐 `geek_gpio_properties[]` |
| realize | 启动失败、退出码 1 | `qemu-system-riscv64: geek-gpio: invalid init-mode 7 (expected 0..2)` | `error_setg(errp, ...)` 填入 `*errp`，`sysbus_realize_and_unref(..., &error_fatal)` 终止 | 校验属性值后再分配 MMIO/IRQ；错误通过 `errp` 上报，勿直接 `exit()` |

### 两个关键机制

- `MemoryRegionOps.valid` / `impl` 的 `min_access_size`、`max_access_size`：`impl` 决定回调实际处理的访问宽度，`valid` 决定 CPU 访存路径 `memory_region_access_valid()` 允许哪些宽度进入回调；两者本卡均设 4，避免 QEMU 自动拆分成 1/2 字节分段调用。注意 qtest `readb`/`writeb` 直接走 `address_space_read/write`，会绕过 `valid` 校验，不能用它证明访问宽度约束。
- `error_setg(errp, ...)` 与 `sysbus_realize` 传播链：设备 realize 只把错误写进 `errp` 并返回；机器侧 `sysbus_realize_and_unref(SYS_BUS_DEVICE(gpio), &error_fatal)` 收到非空 `*errp` 后由 `error_fatal` 打印 `qemu-system-riscv64: <message>` 并退出码 1。若机器侧传 `&error_abort` 则直接 SIGABRT，传本地 `Error *err` 则可自定义恢复策略。

## 复跑

前置：QEMU 11.1.2 源码树已应用 GS-002～GS-009 + `gs010-custom-gpio-qom.patch`。把好二进制与坏二进制分别放到两个目录且命名 `qemu-system-riscv64`，避免 stderr 前缀泄露临时文件名。

```sh
# 1) 主补丁（正常机器）
patch -p1 < gs011-mmio-side-effect-debug.patch
ninja -C build qemu-system-riscv64
cp build/qemu-system-riscv64 "$GOOD_DIR/qemu-system-riscv64"

# 2) 非法访问 + 副作用绿侧
python3 run_debug.py --qemu "$GOOD_DIR/qemu-system-riscv64" --mode illegal
python3 run_debug.py --qemu "$GOOD_DIR/qemu-system-riscv64" --mode side-effect

# 3) 叠加坏补丁编译坏二进制，复现两类启动报错
patch -p1 < gs011-bad-property-realize.patch
ninja -C build qemu-system-riscv64
cp build/qemu-system-riscv64 "$BAD_DIR/qemu-system-riscv64"
python3 run_debug.py --qemu "$GOOD_DIR/qemu-system-riscv64" \
  --qemu-bad "$BAD_DIR/qemu-system-riscv64" --mode bad-property

# 4) 撤回坏补丁恢复好机器
patch -p1 -R < gs011-bad-property-realize.patch
ninja -C build qemu-system-riscv64

# 一次性跑完三类（生成 run1.log）
python3 run_debug.py --qemu "$GOOD_DIR/qemu-system-riscv64" \
  --qemu-bad "$BAD_DIR/qemu-system-riscv64" --mode all
```

脚本把 QEMU 绝对路径与临时目录替换为 `$QEMU` / `$QEMU_BAD` / `$TMP` / `$HOME`，日志中不出现真实路径、用户名或主机名。

## 已知边界

- `IRQ_STATUS` 是本卡为演示「读有副作用」新增的教学寄存器，不在 GS-010 规格中；它记录输入方向引脚变化，不驱动 IRQ 输出线，写入被忽略并打 `LOG_GUEST_ERROR`。
- 坏补丁仅供复现 `error_setg` 与坏属性传播，不能用于正常启动；`GEEK_GPIO_INJECT_UNKNOWN_PROP` 环境变量用于在同一坏二进制上切换未知属性分支。
- qtest 访问长度绕过 `MemoryRegionOps.valid` 的边界与 GS-010 一致；验证真实 CPU 访问宽度需经 TCG `lb`/`sb` 或 `LOG_INVALID_MEM`。
- `IRQ_STATUS` 已进 `vmstate`，但未做跨机迁移实测。
