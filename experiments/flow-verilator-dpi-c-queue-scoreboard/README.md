# Verilator DPI-C 双端队列记分板实验

**对应教程**：https://geek-doc.cn/eda/flow-verilator-dpi-c-queue-scoreboard.html （上线后生效）

用一个 16 深度、32 位宽的同步 FIFO 当 DUT，演示如何经 DPI-C 把 SystemVerilog
测试平台与 C++ 参考模型接成完整记分板（scoreboard）：

- SV 侧每接受一笔写入，就经 DPI **导入函数**把交易送进 C++ 的 `std::deque`
  参考队列（FIFO 基准）；
- DUT 每输出一笔，SV 再调导入函数 `ref_check`，C++ 从队首弹出期望值逐位比对，
  发现不一致时经 DPI **导出任务** `sv_report_mismatch` 回调 SV 打印首错；
- 全部交易完成后做结束对账：参考队列排空、比对笔数、错笔数与 64 位校验和。

## 目录

```
rtl/sync_fifo.sv      DUT：同步 FIFO（FWFT 读口），定义 INJECT_BUG 后注入确定性错序
tb/tb_top.sv          SV testbench：DPI import/export 声明、随机激励、在线比对、结束对账
cpp/scoreboard.cpp    C++ 参考模型：std::deque + 首错回调 + 校验和
cpp/tb_main.cpp       仿真主程序：翻时钟、逐拍 eval、按 tb_status 返回退出码
Makefile              正常版与错序版两个构建目标
run.sh                一键复现：构建、1000 笔 PASS、错序阴性对照
```

## 复现

环境要求 Verilator 5.x、g++/clang++、GNU make。

```bash
make run        # 正常 DUT，1000 笔随机交易，期望 SCOREBOARD PASS、退出码 0
make run-bug    # 错序 DUT（+define+INJECT_BUG），期望首错上报、退出码 1
bash run.sh     # 两条链路一次跑完并核对退出码
```

随机激励用 SV 实现的 xorshift32，种子由 `+SEED=<整数>` 指定（默认 20261202），
同种子结果完全可复现。`make clean` 删除 `obj_dir` 与 `obj_dir_bug`。

## 预期结果（SEED=20261202，Verilator 5.054 / Apple clang 21 / macOS）

正常版：

```
[TB] drain check: remaining=0 checked=1000 errors=0 checksum=0x0000000178f09bfc
[TB] SCOREBOARD PASS: 1000 transactions matched in order
exit code: 0
```

错序版（第 500 次弹出，即 output#499，读口跳到下一项）：

```
[SB-CALLBACK] MISMATCH output#499 expected txn#499 data=0x5a4e3fd4 got data=0xf311edd7
[TB] drain check: remaining=0 checked=1000 errors=1 checksum=0x000000002a4f3ffa
[TB] SCOREBOARD FAIL
exit code: 1
```
