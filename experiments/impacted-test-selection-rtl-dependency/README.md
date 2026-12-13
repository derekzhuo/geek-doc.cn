# RTL 影响面测试选择实验（impacted-test-selection-rtl-dependency）

**对应教程**：https://geek-doc.cn/eda/flow-impacted-test-selection-rtl-dependency.html （上线后生效）

用一个三模块 SystemVerilog 设计（ALU / 同步 FIFO / CRC-8，经 `dut_top` 集成，共享 `types_pkg`）演示回归测试的影响面选择：改动后只跑依赖图上受影响的 testbench，并通过依赖审计与全量回退兜住漏边风险。

## 目录结构

```
rtl/            设计源码（types_pkg.sv 共享 package + 3 个叶子模块 + dut_top）
rtl/variants/   三种改动变体：叶子模块等价改写、package 增量参数、（构建选项见 sim/variants）
tb/             4 个 testbench：tb_alu / tb_fifo / tb_crc / tb_top
sim/
  deps.tsv          模块→testbench 依赖清单（正确版）
  deps-broken.tsv   故意漏掉 tb_top→types_pkg 一条边的清单（阴性对照）
  audit-manifest.sh 用静态符号引用分析（module/package 符号索引 + 传递闭包）做 ground truth 审计清单
  select-tests.sh   影响面选择器；审计失败/构建脚本改动/未覆盖路径三种情况回退全量
  run-test.sh       按清单取源文件编译并仿真单个 testbench
  run-suite.sh      串行跑一组 testbench，统计数量、通过数、耗时
  matrix.sh         全场景矩阵驱动
Makefile
run.sh / verify.sh / run-in-docker.sh
results/        运行产物（gitignore，矩阵日志与 summary.tsv）
```

## 复现方式

需要 Icarus Verilog 12+（本机）或 Docker：

```bash
make matrix          # 本机跑全场景矩阵
make test            # 只跑全量回归
bash verify.sh       # 发布前校验：审计 + 全量回归 + 漏边回退

bash run-in-docker.sh   # 在 geek-eda:ccache 镜像内跑（推荐，环境固定）
```

## 实验场景

1. **叶子模块改动**（`rtl/crc.sv` 等价改写）：只选中 `tb_crc`、`tb_top`。
2. **共享 package 改动**（`types_pkg` 新增操作码）：选中所有 package 消费者 `tb_alu`、`tb_fifo`、`tb_top`，不依赖 package 的 `tb_crc` 排除。
3. **构建脚本改动**（编译选项文件）：所有 testbench 共享，直接全量回退。
4. **漏边阴性对照**：`deps-broken.tsv` 漏掉 `tb_top→types_pkg`；关闭审计时选择器会漏选 `tb_top`，开启审计后审计失败并触发全量回退，4 个 testbench 全跑。

## 实测环境

- 镜像 `geek-eda:ccache`：Ubuntu 24.04.5、Icarus Verilog 12.0、g++ 13.3.0
- 实测输出见 `results/summary.tsv` 与各场景日志（运行后生成）
