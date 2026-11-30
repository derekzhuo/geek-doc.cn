# packed struct 位布局检查

**对应教程**：https://geek-doc.cn/chip-design/verification/dv-packed-struct-bit-layout-check.html（上线后生效）

这个最小实验用独立协议常量检查 SystemVerilog `packed struct` 的字段顺序、位选位置和总宽度。报文固定为 32 位：`tag[31:24]`、`channel[23:20]`、`valid[19]`、`sequence[18:12]`、`reserved[11:0]`。测试激励为 `A5 / D / 1 / 2A / ABC`，独立期望串为 `32'hA5DAAABC`。

## 运行

需要 Icarus Verilog 13.0 和 Verilator 5.054；其他版本可能产生不同诊断文本。

```bash
make run
make negative-control
bash test-diagnostic-guard.sh
```

`make run` 先验证正常结构，再交换 `valid` 与 `sequence` 的声明顺序并要求仿真以 1 失败，最后恢复原顺序复跑。交换版必须同时给出精确整字、总宽度、`valid`、`seq` 和失配计数诊断。另用 Verilator 检查一个独立的 32 位到 31 位赋值，要求出现 `WIDTHTRUNC`。脚本或工具失败会向 Make 传播；`make negative-control` 故意要求故障结构通过，因此应以非零状态结束。`test-diagnostic-guard.sh` 分别遮蔽四类关键诊断，确认运行脚本不会因其他非零退出而误收反例。

真实运行结果保存在 `results/run1.log`。编译中间文件放入临时 `.build`，退出时自动删除。
