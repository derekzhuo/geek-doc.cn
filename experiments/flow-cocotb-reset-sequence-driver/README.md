# flow-cocotb-reset-sequence-driver

**对应教程**：https://geek-doc.cn/eda/flow-cocotb-reset-sequence-driver.html

cocotb 2.1 复位时序与驱动-采样事件顺序最小实验：DUT 是一个同步复位（低有效）使能计数器 `sync_counter`，复位只在 `posedge clk` 上生效。三个用例围绕同一条事件顺序问题展开对照：

| 用例 | 写法 | 结果 |
|---|---|---|
| `test_golden_three_phase` | 复位保持两个周期 -> 下降沿撤销复位 -> 下降沿驱动 `en` -> 下个上升沿后 1ns 采样 | PASS，count 逐拍 1/2/3/4 |
| `test_early_reset_release_sees_x` | 复位脉冲夹在两个上升沿之间（沿后 1ns 拉低、保持 2ns 释放；全新会话里即 1ns→3ns），不覆盖任何 `posedge` | 断言失败：全新仿真会话中 count 保持 `XXXX`，同步复位等于没复位 |
| `test_same_edge_drive_race` | `RisingEdge` 返回的同一拍立刻驱动 `en`，沿后 1ns 探测 | 断言失败：本拍 RTL 采样到的仍是旧值，count=0（期望 1），激励晚一拍生效 |

两个阴性对照用 `@cocotb.test(expect_fail=True)` 标记，默认回归保持通过，失败堆栈仍完整打印。设置环境变量 `RAW_FAIL=1` 可关闭该标记，让两个反例以真实 `FAIL` 收口，make 以非零退出码结束。

## 复现

需要 Docker 镜像 `geek-eda:0.4-flow`（cocotb 2.1.0 + Icarus Verilog 12.0）：

```bash
# 默认回归：3 个用例全过（两个反例以 expected failure 计为通过）
docker run --rm -v "$PWD":/work -w /work geek-eda:0.4-flow bash run.sh

# 单独在全新仿真会话中观察早期释放复位的 XXXX
docker run --rm -e COCOTB_TEST_FILTER=test_early_reset_release_sees_x \
  -v "$PWD":/work -w /work geek-eda:0.4-flow \
  bash -lc 'source /opt/venvs/cocotb/bin/activate && make clean >/dev/null 2>&1; make SIM=icarus'

# 未修饰的真实失败汇总：TESTS=3 PASS=1 FAIL=2
docker run --rm -e RAW_FAIL=1 -v "$PWD":/work -w /work geek-eda:0.4-flow \
  bash -lc 'source /opt/venvs/cocotb/bin/activate && make clean >/dev/null 2>&1; make SIM=icarus'
```

## 文件

- `sync_counter.v`：同步复位使能计数器（参数化位宽，默认 4 位）
- `test_reset_seq.py`：三组对照用例，cocotb 2.1 原生 `async/await` API
- `Makefile`：`SIM=icarus`，cocotb-config 注入 Makefile.sim
- `run.sh`：容器内激活虚拟环境后执行 `make clean` 与 `make SIM=icarus`
