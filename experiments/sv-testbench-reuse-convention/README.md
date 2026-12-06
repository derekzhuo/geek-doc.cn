# sv-testbench-reuse-convention

**对应教程**：https://geek-doc.cn/soc-qemu/foundation/sv-testbench-reuse-convention.html

不依赖 UVM、不依赖商用仿真器的轻量分层测试平台示例。同一个参数化流式包 FIFO（`rtl/stream_fifo.sv`，valid-ready 握手、深度 4、带 `in_last/out_last` 包边界与 `fill_cnt` 状态）上跑三类用例，分别用两种载体实现同一套 driver / sink / monitor / checker 分层：

- `sv/`：SystemVerilog 模块级组件，iverilog 13 / vvp 直接运行。受 iverilog 13 语言子集限制（class 不能持有接口句柄、class 属性不支持非组合数组、字符串 case 标签会触发编译器断言），组件以 module + 任务的形态承载，复用粒度是「端口 + 任务」。
- `cpp/`：Verilator 5.054 编译 DUT，C++ class 承载同样的四个角色，协程式调度（每个时钟周期低相驱动、沿前快照、上升沿采样）。

## 目录

```
rtl/stream_fifo.sv      可综合流式包 FIFO（唯一 DUT，两种载体共用）
sv/tb_components.sv     stream_driver / stream_sink / stream_monitor / stream_checker
sv/tb_top.sv            plusarg 选 directed / random / error 三类用例
cpp/stream_agents.h     C++ 四组件声明与记分板实现
cpp/tb_top.cpp          Verilator 驱动入口，同样三类用例
results/regression.txt  本机实测全量输出
Makefile                lint / test / test-vlt / clean 统一入口
```

## 复现

```bash
make lint          # iverilog -Wall 编译 + Verilator --lint-only -Wall
make test          # iverilog/vvp 依次跑 directed/random/error
make test-vlt      # Verilator 编译 C++ 驱动层并跑同一组三类用例
make clean
```

## 三类用例

| 用例 | 激励策略 | 判定点 |
|---|---|---|
| directed | 3 个定长包、已知向量 | 6 个节拍逐拍比对，零违例 |
| random | 固定种子 LCG，12 个包、包长 1..6、拍间间隙 0..3、随机反压 | 42 个节拍全序比对，重复运行输出逐字一致 |
| error | 下游定长反压 26 拍 + FIFO 满时篡改 parked 数据 | max_stall=26，协议违例精确报 1 次，DUT 不收入脏数据 |

通过标记固定为 `TB_REUSE_TEST_PASS test=<用例> errors=0 ...`，回归脚本可直接 grep。随机用例所有种子写死在源码中，不依赖运行时熵源，两次 `make test` 输出应逐字相同。

## 实测环境

- macOS（Darwin 25.5.0），Icarus Verilog 13.0，Verilator 5.054（2026-11-01 构建），GNU Make 3.81。
- 完整实测输出见 `results/regression.txt`。
