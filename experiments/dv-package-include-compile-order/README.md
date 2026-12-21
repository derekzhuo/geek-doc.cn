# package 与 include 编译顺序实验

**对应教程**：https://geek-doc.cn/chip-design/verification/dv-package-include-compile-order.html （文章上线后生效）

这个最小工程用同一个 12 位 `packet_t` 演示三件容易混在一起的事：

1. package 必须按依赖顺序提供给编译器；被依赖的 `common_pkg` 要排在 `types_pkg` 前，`types_pkg` 要排在使用类型的 DUT 和 testbench 前。
2. `` `include `` 是文本展开。无保护版本的 module 连续 include 同一头文件两次，会产生 typedef 重定义；另一个结构相同的 guarded 模块保持两次 include，只换成 guard 版本，第二次展开因此为空。
3. 多个 testbench 与 DUT 共同引用 `types_pkg::packet_t`、`common_pkg::DATA_W` 和 `types_pkg::MAX_LEN`，避免各自复制类型后发生宽度漂移。

## 目录

- `rtl/common_pkg.sv`：数据位宽 `DATA_W=8` 与 `data_word_t`。
- `rtl/types_pkg.sv`：依赖 `common_pkg`，定义 12 位 packed struct `packet_t` 和长度上限 `MAX_LEN=12`。
- `rtl/packet_unpacker.sv`：使用共享类型的简单解包模块。
- `tb/tb_shared_contract.sv`：独立核对位宽、上限与 packed 值 `12'hf04`。
- `tb/tb_packet_unpacker.sv`：两组输入、六项检查。
- `tb/tb_copied_typedef.sv`：故意复制成 13 位结构体，观察 `5'd16` 被截成 `4'd0` 后误判合法。
- `include/`：无保护与有保护的同一份类型定义。
- `results/run1.log`：一次完整运行的命令、诊断、退出码与通过结果。

## 环境与运行

验证环境：macOS 26.5.2，x86_64；Icarus Verilog 13.0 (stable) (v13_0)；Verilator 5.054 2026-11-01。

顺序实验把两个变量分开，避免组合错序造成错误归因：

| 探针 | 源文件顺序 | Icarus 结果 | Verilator 结果 |
|---|---|---|---|
| 仅消费者前置 | `tb_shared_contract.sv → common_pkg.sv → types_pkg.sv` | 退出 8 | 退出 1，4 个错误 |
| 仅包依赖倒置 | `types_pkg.sv → common_pkg.sv → tb_shared_contract.sv` | 退出 2 | 退出 1，1 个错误 |

工程共有三个 package 相关 TB（共享契约、DUT 功能回归、复制 typedef 漂移）和两个 include 对照 TB（无保护、guarded）。两个 include TB 是独立编译的 module，不是同一个 module 的一次失败和一次恢复。

```bash
make run
```

或保存完整记录：

```bash
make evidence
```

脚本要求错误顺序和无保护重复 include 编译失败，也要求复制类型的仿真以 1 退出；这些是预期反例。两个共享 package 回归必须以 0 退出，最终脚本才打印 `run_exit=0`。因此 `make run` 成功表示所有预期失败和修复后通过都已核对，并不表示每个故意损坏的用例都编译成功。

只运行修复后的主回归：

```bash
iverilog -g2012 -s tb_packet_unpacker \
  -o packet.vvp \
  rtl/common_pkg.sv rtl/types_pkg.sv rtl/packet_unpacker.sv \
  tb/tb_packet_unpacker.sv
vvp packet.vvp
```

Verilator 的顺序结论只代表上述 5.054 版本和命令行写法；其他工具、编译单元模式或增量库流程应以各自实际诊断为准。本实验不涉及 UVM、综合或跨语言结构体布局。
