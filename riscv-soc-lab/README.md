# riscv-soc-lab

一个从零搭建教学 RISC-V SoC 的最小工程骨架，配套数字 IC 工场的 RISC-V SoC + QEMU 系列教程。本仓当前只固化**目录契约和工具链冒烟用例**，后续 RTL、测试台、固件、QEMU 模型与 Linux 联调都按这里的边界增量入库。

**对应教程**：https://geek-doc.cn/soc-qemu/foundation/riscv-soc-repository-layout.html 与 https://geek-doc.cn/soc-qemu/foundation/riscv-soc-open-source-toolchain.html （随站点发布生效）。

## 目录边界

| 目录 | 放什么 | 不放什么 |
|---|---|---|
| `rtl/` | 可综合 RTL 源码 | 测试台、波形、网表 |
| `tb/` | 测试台与定向/随机激励 | 业务 RTL |
| `sim/` | 仿真/综合生成物（已 gitignore） | 任何需要长期留存的源码 |
| `fw/` | 裸机固件、链接脚本、启动代码 | Linux 内核与根文件系统 |
| `linux/` | 设备树、内核配置、rootfs 制作脚本 | 裸机启动代码 |
| `qemu-model/` | 与 RTL 寄存器语义对齐的 QEMU 自定义设备模型 | 通用 `virt` 平台教程素材 |
| `doc/` | 接口约定、寄存器表、地址图等工程文档 | 发布到站点的营销文案 |

第三方代码、大体积二进制和生成物不入库；每个目录的取舍在各自的 README 里写明。

## 复现方式

```bash
make help     # 查看全部目标
make sim      # iverilog 编译并运行最小计数器测试台
make lint     # Verilator 可综合子集 lint
make synth    # Yosys 通用工艺综合冒烟
make clean    # 清理 sim/build 生成物
```

`make sim` 末尾打印 `SOC_LAB_SIM_PASS` 即工具链与最小 RTL 闭环通过。需要 iverilog、Verilator、Yosys 在 PATH 中；QEMU 自省与 RISC-V 调试在后续教程展开。
