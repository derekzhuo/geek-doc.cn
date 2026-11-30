# module 端口位宽连接审计

**对应教程**：https://geek-doc.cn/chip-design/verification/dv-module-port-width-connection-audit.html（上线后生效）

这组最小实验专查模块实例端口，不讨论普通连续赋值的扩位教程。所有用例共用 8 位输入、8 位输出的 `port_width_leaf`，分别覆盖命名/位置连接、4→8 位隐式扩展、16→8 位隐式截断，以及未声明网络造成的 `IMPLICIT → WIDTHTRUNC → WIDTHEXPAND` 告警链。

## 环境与复现

本次记录使用 Verilator 5.054 2026-11-01 rev vUNKNOWN-built20261101，在 x86_64 Mac、macOS 26.5.2 上运行。进入本目录后：

```bash
make run
```

脚本逐个执行 `verilator --lint-only -Wall --top-module <用例名> port_width_leaf.sv <用例名>.sv`，要求五个 broken 用例都以 1 退出，并核对专码、数量和源码行号；随后要求五个 fixed 用例及一个局部 waiver 用例都以 0 退出且没有告警。完整结果写入 `results/run.log`。

`make negative-control` 故意把已知的 `named_expand_broken` 当成应当零告警通过的用例。正常工作的检查脚本会因此以 1 退出，并把原始输出留在 `results/negative-control.log`；这个目标预期失败，用来证明检查器不是无条件打印 PASS。恢复方式是不带参数重新执行 `make run`。

## 文件划分

- `named_*`：命名端口连接；broken 直接接宽窄不一的网络，fixed 用拼接或位选写明意图。
- `positional_*`：位置端口连接；保持子模块端口顺序，只改变连接表达式。
- `implicit_*`：broken 未声明 `implicit_bus`，fixed 声明 8 位网络并显式补零。
- `waived_trunc.sv`：只在已评审的实例周围关闭 `WIDTHTRUNC`，用于展示 waiver 的边界，不是推荐修复。
- `results/`：真实运行记录；没有编译产物，lint 临时文件退出时自动清理。

告警消失只说明这一版本、这一组选项下不再触发静态诊断，不证明数值转换策略、端口协议或系统功能正确。
