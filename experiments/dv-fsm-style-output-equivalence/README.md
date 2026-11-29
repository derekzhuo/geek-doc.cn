# FSM 三种过程写法输出等价对照

**对应教程**：https://geek-doc.cn/chip-design/verification/dv-fsm-style-output-equivalence.html

用同一组合法激励比较一段式、两段式和三段式 FSM，并注入缺失次态保持默认值的故障。正常版逐拍比较状态、`busy` 和 `done`；故障版必须由原始 `vvp` 以非零状态退出。

## 文件

- `fsm_one.v`：单个时序过程，在同一拍提交次态及该次态对应的 Moore 输出。
- `fsm_two.v`：状态寄存过程与次态/输出组合过程。
- `fsm_three.v`：状态寄存、次态组合、输出组合三个过程。
- `fsm_three_fault.v`：删除次态组合过程的保持默认值。
- `tb_style_equivalence.v`：24 拍定向激励与三组两两比较。
- `run.sh`：编译、正常运行、故障注入和结果核验。
- `run.log`：Icarus Verilog 13.0 的完整运行记录。

## 运行

需要 Bash 和 Icarus Verilog 13.0。在干净目录执行：

```bash
git clone https://github.com/derekzhuo/geek-doc.cn.git
cd geek-doc.cn/experiments/dv-fsm-style-output-equivalence
./run.sh
```

正常结果为：

```bash
SUMMARY normal: cycles=24 checks=216 mismatches=0 PASS
```

故障版在第 8 拍首次暴露陈旧次态复用，原始结果为：

```bash
SUMMARY fault-injection: cycles=24 checks=216 mismatches=18 FAIL
RAW fault vvp exit=1 (nonzero required)
```

`run.sh` 不会因为看到非零状态就直接通过。它还要求正常/故障完整合计各精确出现一次，并精确匹配故障机制诊断；全部成立后才输出最终回归通过行。编译生成的 `build/` 可用 `rm -rf build` 删除。

## 比较边界

三个正常实现采用同一状态编码和 Moore 输出定义，并在时钟上升沿后的稳定点采样。这个实验只覆盖给定 24 拍序列，不替代全输入空间的形式化等价证明，也不主张任意寄存输出、Mealy 输出都与组合 Moore 输出逐拍相同。
