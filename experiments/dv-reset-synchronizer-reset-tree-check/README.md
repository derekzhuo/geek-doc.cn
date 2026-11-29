# 复位同步器结构检查定向实验

**对应教程**：https://geek-doc.cn/chip-design/verification/dv-reset-synchronizer-reset-tree-check.html

## 复现

安装 Icarus Verilog、Verilator 5.x 和支持 `node:` 内置模块的 Node.js 后，在本目录执行：

```bash
make run
```

脚本比较直接异步释放、一级同步释放和两级同步释放三种结构，共用五档复位释放相位。Verilator 负责 lint 与结构 JSON 导出，核验器读取实际实例、数据链和每个寄存器的复位端；Icarus 负责四态行为仿真。故障宏 `BUG_ONE_STAGE_ONLY` 将两级结构旁路成一级，原始故障仿真必须退出 1，正常与恢复必须退出 0。

完整日志逐字对比 `expected/`，CSV 与日志逐字段交叉核对，正常与恢复日志及 CSV 必须完全一致。最后还有 `diff -u expected/run.log results/run.log`，覆盖命令头、结构检查、lint 结果、退出码和汇总，而不是只搜索一个成功标记。

## 教学模型边界

- 第一级教学寄存器的释放窗口为 2000 ps，后续寄存器窗口为 0；该数值只用于构造可重复反例，不是任何真实器件参数。
- 直接结构在目标沿采数据，一级和两级结构分别多一拍、两拍到达下游。窗内释放用 X 表示保守未知，并在后续拍传播。
- 所有寄存器均在 `negedge rst_n` 异步清零；`sync_stages` 专指输出寄存器之前的同步级数，因此一级结构共有两个寄存器，两级结构共有三个寄存器。
- 本实验用于检查结构与定向行为，不证明亚稳态解析时间、MTBF、复位树偏斜或 STA 签核通过。真实设计仍需目标库、PVT、约束、恢复/移除检查和实现后的复位树证据。
- Verilator 对教学时间戳模型关闭 `DECLFILENAME/BLKSEQ/PROCASSINIT/UNSIGNED` 四类已知告警；其余 `-Wall` 检查保留。结构 JSON 与 lint 日志由本机真实工具生成。

`build/`、`results/` 中的文件由 `make run` 重新生成，不属于源码输入；`expected/` 保存独立审定的完整期望日志。
