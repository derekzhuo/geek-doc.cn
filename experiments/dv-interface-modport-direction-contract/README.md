# interface modport 方向契约

**对应教程**：https://geek-doc.cn/chip-design/verification/dv-interface-modport-direction-contract.html（上线后生效）

这组最小实验让主端和从端共用 `link_if`，再分别把 `master.ready`、`slave.req` 两个输入方向成员当作输出驱动。合法对照包含直接连接和经过 `master_shell` 转发一层两种结构，避免把端口语法失败与方向违例混为一谈。

## 环境与复现

本次记录使用 x86_64 Mac、macOS 26.5.2，Icarus Verilog 13.0、Verilator 5.054 和 Yosys 0.47。进入本目录后执行：

```bash
make run
```

脚本对四个顶层分别尝试 Icarus 编译和 Verilator lint。当前 Icarus 对合法与反向用例都在 ANSI 风格的 `link_if.master` 或 `link_if.slave` 端口声明处退出 10，因此这些结果只说明该写法的解析边界，不是方向检查。Verilator 对两个合法顶层退出 0，对两个反向驱动分别在 `endpoints.sv:10:16`、`endpoints.sv:14:16` 报告 `Attempt to drive input-only modport` 并退出 1。

Yosys 边界用例虽然退出 0，却出现成员名被隐式声明的警告，且反向驱动没有方向诊断；退出 0 不能当作 modport 语义已验证。两个合法 Verilator 模型还分别由独立 C++ 程序调用 `eval()`，要求顶层 `req=1`、`ready=1`，否则仿真进程退出 1。

`make negative-control` 故意要求已知的主端反向驱动退出 0。脚本仍先绑定精确错误文本、源码位置和实例路径，再拒绝矛盾的退出码期望，因此该目标以 1 结束。随后不带参数执行 `make run` 可恢复完整检查。`make evidence` 连续执行这两步，打印 `negative_control_exit=1` 与 `recovered_full_audit_exit=0`，并在任一状态不符时以非零退出。

## 文件划分

- `link_if.sv`：共享信号及 `master`、`slave` 两组方向声明。
- `endpoints.sv`：合法端点、两个反向驱动端点及一层主端转发模块。
- `top_legal.sv`、`top_hier_legal.sv`：合法直接与层级连接。
- `top_master_reverse.sv`、`top_slave_reverse.sv`：主从两端的独立反向驱动故障。
- `sim_main_legal.cpp`、`sim_main_hier.cpp`：不依赖接口诊断的独立功能检查。
- `run.sh`：核对原始退出码、精确诊断、支持边界和恢复结果。
- `results/`：本地运行记录；临时编译目录退出时自动删除。

静态方向检查只回答某角色能否驱动某成员，不证明请求与就绪协议符合系统时序，也不能替代跨仿真器的完整特性测试。
