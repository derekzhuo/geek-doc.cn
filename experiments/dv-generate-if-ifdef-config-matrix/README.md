# generate if 与 ifdef 的 2×2 配置实验

**对应教程**：https://geek-doc.cn/chip-design/verification/dv-generate-if-ifdef-config-matrix.html

这个小设计用参数 `USE_ADD` 选择加法核或异或核，用编译宏 `CFG_MASK_A` 选择是否把输入 `a` 的低四位保留下来。两条配置轴分别发生在 elaboration 和预处理阶段，不能用一种产物代替另一种证据。

## 运行

需要 Icarus Verilog 13.0 与 Node.js。进入本目录后执行：

```bash
make run
```

脚本依次编译并运行 `p0m0`、`p1m0`、`p0m1`、`p1m1`，随后定义 `CFG_UNKNOWN_CORE` 制造未知模块错误，要求编译非零退出且诊断包含 `Unknown module type: unknown_config_core`。最后恢复 `p1m1` 配置重新编译运行，并要求 CSV 与原始 `p1m1` 逐字节一致。

`expected.tsv` 是独立固定的参考表，共四个配置、十六个向量。`validate_results.mjs` 还检查每个配置只出现预期的实例路径、预处理结果只保留目标宏分支、预处理文件仍同时包含两个 generate 备选分支，以及四份 VVP 可执行文件哈希均不同。任一正常编译或仿真失败都会让 `make run` 失败；负向测试不会因为非零退出而直接放行，必须同时匹配指定原因。

## 产物

`logs/` 保存四组与恢复组的 `.pp.sv`、`.vvp`、`.csv`、编译/运行日志和退出码，以及负向编译日志与退出码。正常与恢复结果用于比较，不要用一次打印的 PASS 替代这些独立产物。
