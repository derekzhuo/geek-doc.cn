# AXI4 五通道握手、反压与 INCR Burst 实验

**对应教程**：https://geek-doc.cn/soc-qemu/foundation/axi4-channels-handshake-burst.html （文章上线后生效）

这个实验用一个单未决事务的教学主从模型观察五通道 VALID/READY 握手。测试会分别延迟 AW、W、B、AR、R 的 READY，检查等待期间 VALID 和载荷是否稳定，并逐拍核对 INCR 地址、WLAST/RLAST 与 `AxLEN + 1`。另一个阴性对照在 READY 为低时撤回 VALID，展示第一拍数据如何丢失。

## 环境

- Icarus Verilog 13.0（支持 `-g2012`）
- 不需要其他依赖

## 运行

```bash
make clean
make run
```

正常结果中的两条关键通过记录如下：

```text
TB_RESULT: PASS checks=127 errors=0
TB_NEGATIVE_RESULT: PASS expected loss reproduced; A was never transferred
```

仿真还会生成 `build/waves.vcd`，可用 GTKWave 查看。`build/` 是可重新生成的目录，不需要提交。

## 实验范围

- 32 位数据、`AxSIZE=2`、对齐 INCR。
- 每次 write/read 只有一个未决 burst，没有 ID、乱序、outstanding、窄传输、WRAP/FIXED 或写数据交织。
- 教学从机要求 AW 先于 W；这是实现限制。完整 AXI4 允许 AW 与 W 按各自通道规则独立推进，不能把这个限制当成协议顺序。
- 4 KiB 边界用 `0xff8` 起、共 4 拍的请求演示：前两拍在 `0xff8/0xffc`，后两拍应从 `0x1000/0x1004` 另发一个两拍 burst。测试中的拆分由 testbench 显式完成，不代表存在自动拆 burst 的硬件。

## 文件

- `rtl/axi4_teaching_master.v`：写地址、写数据、写响应与读地址、读数据控制。
- `rtl/axi4_teaching_slave.v`：锁存地址和长度、按拍写读存储、产生响应与 LAST。
- `tb/tb_axi4_channels.v`：五通道反压、稳定性、地址/长度/LAST 和边界断言。
- `tb/tb_valid_drop_negative.v`：VALID 在等待 READY 时撤回的阴性对照。
- `results/run1.log`：一次完整运行的原始输出。
