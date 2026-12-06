# riscv-rtl-coding-style：SystemVerilog RTL 编码规范正误例对照

**对应教程**：https://geek-doc.cn/soc-qemu/foundation/riscv-rtl-coding-style.html （上线后生效）

同一组迷你接口（时钟、复位、valid/ready/data）下的两份 SystemVerilog 模块：

- `good/good_packet.sv`：合规模块。参数化位宽、`clk`/`rst_n` 命名、`always_ff` 非阻塞赋值、`always_comb` 组合逻辑、valid-ready 反压保持，iverilog 与 Verilator 双工具 `-Wall` 零告警。
- `bad/bad_packet.sv`：违例模块。刻意集中命名违例、异步高有效复位、时序逻辑阻塞赋值、位宽截断/隐式扩展、未驱动与未使用信号、不完整敏感表六类问题，仅供 lint 对照，禁止在真实工程复用。
- `tb/tb_good_packet.sv`：合规模块的定向测试台，覆盖复位初态、两次正常握手与一次下游反压。

## 复现方式

```bash
make lint       # good/ 与 bad/ 分别跑 iverilog -Wall 与 Verilator -Wall
make test       # iverilog/vvp 跑合规模块测试台，末尾打印 RTL_STYLE_TEST_PASS
make clean      # 清理 build/ 与 obj_dir/
```

工具版本：Icarus Verilog 13.0、Verilator 5.054。`make lint-bad` 的非零退出是预期行为，违例告警本身就是实验对象；Makefile 用减号前缀容忍该退出码并把完整输出留在 `build/` 日志里。
