# flow-cocotb-stream-scoreboard-queue

**对应教程**：https://geek-doc.cn/eda/flow-cocotb-stream-scoreboard-queue.html

cocotb 2.1 队列记分板（scoreboard）最小实验：DUT 是一个一拍输出寄存器加一拍 skid 缓冲的 valid/ready 流缓冲 `stream_skid_buf`，下游停顿时仍能吸收一笔输入，`s_ready` 仅在 skid 槽被占满时拉低。参考模型只认握手事实——driver 每看到一笔输入握手（`s_valid && s_ready`）就把数据放进 `collections.deque`，monitor 每看到一笔输出握手（`m_valid && m_ready`）就从队首取出比对，首处不一致立即抛 `AssertionError`，用例结束再确认参考队列排空（无丢失、无残留）。

| 用例 | 激励形态 | 实测结果 |
|---|---|---|
| `test_continuous_stream` | 24 笔连续流，valid 常高、下游常 ready | checked=24 leftover=0，275 ns 收口 |
| `test_input_bubbles` | 24 笔，valid 概率 0.6 的输入气泡，下游常 ready | checked=24 leftover=0，700 ns 收口 |
| `test_backpressure` | 32 笔，valid 0.9、下游 ready 概率 0.5 | checked=32 leftover=0，1395 ns 收口，skid 缓冲被反复填满又排空 |
| `test_corruption_caught` | 故障 DUT 上 16 笔连续流，第 8 笔（下标 7）输出被按位取反 | 记分板在首处不一致即报错：`got 0x35 expected 0xca`（0xca ^ 0xff = 0x35），91 ns 定位 |

故障注入由顶层参数 `FAULT_EN` 控制，编译期通过 `-Pstream_dut.FAULT_EN=1` 传入，只改数据通路、不动握手时序。反例用 `@cocotb.test(expect_fail=True)` 标记，默认回归保持通过；设置 `RAW_FAIL=1` 关闭该标记后，同一故障以真实 `FAIL` 收口，make 以非零退出码结束。

## 复现

需要 Docker 镜像 `geek-eda:0.4-flow`（cocotb 2.1.0 + Icarus Verilog 12.0 + Python 3.12.3）：

```bash
# 正常 DUT：3 个用例全过，故障用例 SKIP；TESTS=4 PASS=3 FAIL=0 SKIP=1
docker run --rm -v "$PWD":/work -w /work geek-eda:0.4-flow bash run.sh

# 故障 DUT + expect_fail：反例以 expected failure 计为通过；TESTS=4 PASS=1 FAIL=0 SKIP=3
docker run --rm -e FAULT_EN=1 -v "$PWD":/work -w /work geek-eda:0.4-flow bash run.sh

# 故障 DUT + RAW_FAIL：露出未修饰的真实 FAIL，配方返回 1，make 以非零退出码收口
docker run --rm -e FAULT_EN=1 -e RAW_FAIL=1 -v "$PWD":/work -w /work geek-eda:0.4-flow bash run.sh
```

## 文件

- `stream_skid_buf.v`：输出寄存器 + skid 寄存器两级 valid/ready 流缓冲（WIDTH=8）
- `stream_dut.v`：测试顶层，`FAULT_EN`/`CORRUPT_INDEX` 参数控制第 8 笔输出取反的故障注入
- `test_stream_scoreboard.py`：`RefScoreboard` 参考模型与四组对照用例，cocotb 2.1 原生 `async/await` API
- `Makefile`：`SIM=icarus`，编译期透传 `FAULT_EN`，cocotb-config 注入 Makefile.sim
- `run.sh`：容器内激活虚拟环境后执行 `make clean` 与 `make SIM=icarus`
