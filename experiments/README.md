# 实验索引

> 本文件由 `node scripts/gen-experiment-index.mjs` 生成，请勿手工编辑。当前共 **572 个实验目录**。

每个实验都有独立目录和 README。教程链接指向中文讲解；“实验材料”列出目录内可见的日志、数据、图或波形，具体复现方式以各实验 README 为准。

## 分类统计

| 分类 | 数量 |
|---|---:|
| 开源 EDA 入门 | 12 |
| 可运行模板 | 21 |
| 排错案例 | 155 |
| 数字设计实验 | 18 |
| 芯片参考与器件实验 | 31 |
| 性能剖析 | 3 |
| 验证方法学 | 4 |
| 综合实验 | 224 |
| EDA 流程实操 | 74 |
| OpenSTA / 时序分析 | 5 |
| Vivado / XSim / XDC | 25 |

## 全部实验

| 分类 | 实验 | 中文教程 | 实验材料 |
|---|---|---|---|
| 开源 EDA 入门 | [eda-lab-cocotb-first-tb](./eda-lab-cocotb-first-tb/) | [教程](https://geek-doc.cn/eda-lab/sim/el-cocotb-first-tb.html) | output/ |
| 开源 EDA 入门 | [eda-lab-iverilog-common-errors](./eda-lab-iverilog-common-errors/) | [教程](https://geek-doc.cn/eda-lab/sim/el-iverilog-common-errors.html) | output/ |
| 开源 EDA 入门 | [eda-lab-iverilog-first-sim](./eda-lab-iverilog-first-sim/) | [教程](https://geek-doc.cn/eda-lab/sim/el-iverilog-first-sim.html) | output/ |
| 开源 EDA 入门 | [eda-lab-iverilog-vcd-wave](./eda-lab-iverilog-vcd-wave/) | [教程](https://geek-doc.cn/eda-lab/wave/el-iverilog-vcd-wave.html) | 图/波形 + 日志/数据 |
| 开源 EDA 入门 | [eda-lab-verilator-binary-sim](./eda-lab-verilator-binary-sim/) | [教程](https://geek-doc.cn/eda-lab/sim/el-verilator-binary-sim.html) | output/ |
| 开源 EDA 入门 | [eda-lab-verilator-coverage](./eda-lab-verilator-coverage/) | [教程](https://geek-doc.cn/eda-lab/sim/el-verilator-coverage.html) | output/ |
| 开源 EDA 入门 | [eda-lab-verilator-lint](./eda-lab-verilator-lint/) | [教程](https://geek-doc.cn/eda-lab/sim/el-verilator-lint.html) | output/ |
| 开源 EDA 入门 | [eda-lab-wave-viewer-compare](./eda-lab-wave-viewer-compare/) | [教程](https://geek-doc.cn/eda-lab/wave/el-wave-viewer-compare.html) | 图/波形 + output/ + 日志/数据 |
| 开源 EDA 入门 | [eda-lab-yosys-common-errors](./eda-lab-yosys-common-errors/) | [教程](https://geek-doc.cn/eda-lab/synth/el-yosys-common-errors.html) | output/ |
| 开源 EDA 入门 | [eda-lab-yosys-show](./eda-lab-yosys-show/) | [教程](https://geek-doc.cn/eda-lab/synth/el-yosys-show-netlist.html) | output/ |
| 开源 EDA 入门 | [eda-lab-yosys-stat-report](./eda-lab-yosys-stat-report/) | [教程](https://geek-doc.cn/eda-lab/synth/el-yosys-stat-report.html) | output/ |
| 开源 EDA 入门 | [eda-lab-yosys-synth-steps](./eda-lab-yosys-synth-steps/) | [教程](https://geek-doc.cn/eda-lab/synth/el-yosys-synth-steps.html) | output/ |
| 可运行模板 | [异步 FIFO 可复用 Verilog 模板（格雷码指针 + 两级同步器）](./tpl-async-fifo-verilog/) | [教程](https://geek-doc.cn/chip-design/beginner/tpl-async-fifo-verilog.html) | 见 README |
| 可运行模板 | [tpl-axi-lite-register-sv：AXI4-Lite 从机寄存器接口模板](./tpl-axi-lite-register-sv/) | [教程](https://geek-doc.cn/chip-design/beginner/tpl-axi-lite-register-sv.html) | 见 README |
| 可运行模板 | [cocotb 最小测试平台 Python 模板实验](./tpl-cocotb-minimal-python/) | [教程](https://geek-doc.cn/chip-design/beginner/tpl-cocotb-minimal-python.html) | 见 README |
| 可运行模板 | [CRC16 SystemVerilog 模板实验（CCITT-FALSE 与 ARC 双配置）](./tpl-crc16-sv/) | [教程](https://geek-doc.cn/chip-design/beginner/tpl-crc16-sv.html) | 日志/数据 |
| 可运行模板 | [CRC8 SystemVerilog 模板实验（逐位 LFSR vs 字节并行）](./tpl-crc8-sv/) | [教程](https://geek-doc.cn/chip-design/beginner/tpl-crc8-sv.html) | 日志/数据 |
| 可运行模板 | [tpl-dockerfile-eda-env：开源 EDA 一体化 Dockerfile 模板](./tpl-dockerfile-eda-env/) | [教程](https://geek-doc.cn/chip-design/beginner/tpl-dockerfile-eda-env.html) | 见 README |
| 可运行模板 | [RTL 提交前 lint 钩子模板（pre-commit + Verilator）](./tpl-git-precommit-rtl-lint/) | [教程](https://geek-doc.cn/chip-design/beginner/tpl-git-precommit-rtl-lint.html) | 见 README |
| 可运行模板 | [IO 约束 XDC 模板 · OpenSTA 验证实验](./tpl-io-constraint-xdc/) | [教程](https://geek-doc.cn/chip-design/beginner/tpl-io-constraint-xdc.html) | 见 README |
| 可运行模板 | [RTL 回归 Jenkinsfile 模板（tpl-jenkinsfile-rtl-regression）](./tpl-jenkinsfile-rtl-regression/) | [教程](https://geek-doc.cn/chip-design/beginner/tpl-jenkinsfile-rtl-regression.html) | 见 README |
| 可运行模板 | [LFSR/PRBS SystemVerilog 模板实验（Galois 与 Fibonacci 两种结构）](./tpl-lfsr-prbs-sv/) | [教程](https://geek-doc.cn/chip-design/beginner/tpl-lfsr-prbs-sv.html) | 日志/数据 |
| 可运行模板 | [tpl-openlane-config-json](./tpl-openlane-config-json/) | [教程](https://geek-doc.cn/chip-design/beginner/tpl-openlane-config-json.html) | 日志/数据 |
| 可运行模板 | [仿真日志解析 Python 模板](./tpl-python-log-parser/) | [教程](https://geek-doc.cn/chip-design/beginner/tpl-python-log-parser.html) | 日志/数据 |
| 可运行模板 | [tpl-regression-shell：仿真回归控制 Shell 脚本模板](./tpl-regression-shell/) | [教程](https://geek-doc.cn/chip-design/beginner/tpl-regression-shell.html) | 见 README |
| 可运行模板 | [SystemVerilog 记分板模板](./tpl-scoreboard-sv/) | [教程](https://geek-doc.cn/chip-design/beginner/tpl-scoreboard-sv.html) | 见 README |
| 可运行模板 | [tpl-sim-makefile —— 仿真工程通用 Makefile 模板](./tpl-sim-makefile/) | [教程](https://geek-doc.cn/chip-design/beginner/tpl-sim-makefile.html) | 见 README |
| 可运行模板 | [STA 时序报告提取 TCL 脚本模板实验](./tpl-sta-report-extract-tcl/) | [教程](https://geek-doc.cn/chip-design/beginner/tpl-sta-report-extract-tcl.html) | 见 README |
| 可运行模板 | [SystemVerilog Assertion 高频模板实验](./tpl-sva-assertions/) | [教程](https://geek-doc.cn/chip-design/beginner/tpl-sva-assertions.html) | 见 README |
| 可运行模板 | [tpl-sync-fifo-verilog：同步 FIFO 两种实现（计数器法 / 指针法）与自校验测试平台](./tpl-sync-fifo-verilog/) | [教程](https://geek-doc.cn/chip-design/beginner/tpl-sync-fifo-verilog.html) | 见 README |
| 可运行模板 | [两级触发器同步器 Verilog 模板（two_flop_sync）](./tpl-two-flop-sync-verilog/) | [教程](https://geek-doc.cn/chip-design/beginner/tpl-two-flop-sync-verilog.html) | 见 README |
| 可运行模板 | [UVM 验证平台骨架模板：可运行简化版与完整 UVM 五件套](./tpl-uvm-testbench-skeleton/) | [教程](https://geek-doc.cn/chip-design/beginner/tpl-uvm-testbench-skeleton.html) | 见 README |
| 可运行模板 | [安全状态机 Verilog 模板](./tpl-verilog-fsm-safe/) | [教程](https://geek-doc.cn/chip-design/beginner/tpl-verilog-fsm-safe.html) | 见 README |
| 排错案例 | [cocotb BinaryValue 迁移与 LogicArray 转换边界](./ts-cocotb-binaryvalue-binstr/) | [教程](https://geek-doc.cn/eda/ts-cocotb-binaryvalue-binstr.html) | 见 README |
| 排错案例 | [cocotb await 边沿误用导致挂死：最小复现工程](./ts-cocotb-fallingedge-misuse/) | [教程](https://geek-doc.cn/eda/ts-cocotb-fallingedge-misuse.html) | 日志/数据 |
| 排错案例 | [cocotb plusargs 与环境变量传参实验](./ts-cocotb-plusargs/) | [教程](https://geek-doc.cn/eda/ts-cocotb-plusargs.html) | 见 README |
| 排错案例 | [ts-cocotb-testfailed-assertion](./ts-cocotb-testfailed-assertion/) | [教程](https://geek-doc.cn/eda/ts-cocotb-testfailed-assertion.html) | 日志/数据 |
| 排错案例 | [ts-cocotb-TimeoutError-drive-read：cocotb with_timeout 超时复现实验](./ts-cocotb-TimeoutError-drive-read/) | [教程](https://geek-doc.cn/eda/ts-cocotb-TimeoutError-drive-read.html) | 见 README |
| 排错案例 | [ts-cocotb-toplevel-lang-error](./ts-cocotb-toplevel-lang-error/) | [教程](https://geek-doc.cn/eda/ts-cocotb-toplevel-lang-error.html) | 见 README |
| 排错案例 | [GTKWave VCD 解析失败复现实验](./ts-gtkwave-vcd-parse-error/) | [教程](https://geek-doc.cn/eda/ts-gtkwave-vcd-parse-error.html) | 见 README |
| 排错案例 | [Icarus Verilog unpacked array 整个 word 越界读写实验](./ts-iverilog-array-word-oob/) | [教程](https://geek-doc.cn/eda/ts-iverilog-array-word-oob.html) | 见 README |
| 排错案例 | [Icarus Verilog 不存在端口名最小复现](./ts-iverilog-cannot-find-port/) | [教程](https://geek-doc.cn/eda/ts-iverilog-cannot-find-port.html) | 日志/数据 |
| 排错案例 | [iverilog 零重复拼接最小复现](./ts-iverilog-concat-repeat-zero/) | [教程](https://geek-doc.cn/eda/ts-iverilog-concat-repeat-zero.html) | 见 README |
| 排错案例 | [iverilog always 块常量位选报错复现](./ts-iverilog-constant-select-always/) | [教程](https://geek-doc.cn/eda/ts-iverilog-constant-select-always.html) | 见 README |
| 排错案例 | [Icarus Verilog 除零与除数保护实验](./ts-iverilog-divide-by-zero/) | [教程](https://geek-doc.cn/eda/ts-iverilog-divide-by-zero.html) | 日志/数据 |
| 排错案例 | [iverilog force/release 最小对照实验](./ts-iverilog-force-release-behavior/) | [教程](https://geek-doc.cn/eda/ts-iverilog-force-release-behavior.html) | 见 README |
| 排错案例 | [Icarus Verilog fork/join 并发调度实验](./ts-iverilog-fork-join-behavior/) | [教程](https://geek-doc.cn/eda/ts-iverilog-fork-join-behavior.html) | 见 README |
| 排错案例 | [Icarus Verilog genvar 与 generate 错误最小复现](./ts-iverilog-genvar-outside-generate/) | [教程](https://geek-doc.cn/eda/ts-iverilog-genvar-outside-generate.html) | 日志/数据 |
| 排错案例 | [ts-iverilog-implicit-wire-definition：iverilog implicit definition of wire 复现](./ts-iverilog-implicit-wire-definition/) | [教程](https://geek-doc.cn/eda/ts-iverilog-implicit-wire-definition.html) | 日志/数据 + 图/波形 |
| 排错案例 | [Icarus Verilog include 搜索路径最小复现](./ts-iverilog-include-file-not-found/) | [教程](https://geek-doc.cn/eda/ts-iverilog-include-file-not-found.html) | 日志/数据 |
| 排错案例 | [Icarus Verilog invalid module item 最小复现](./ts-iverilog-invalid-module-item/) | [教程](https://geek-doc.cn/eda/ts-iverilog-invalid-module-item.html) | 见 README |
| 排错案例 | [iverilog -P 参数覆盖实验](./ts-iverilog-param-override-dashP/) | [教程](https://geek-doc.cn/eda/ts-iverilog-param-override-dashP.html) | 见 README |
| 排错案例 | [Icarus Verilog 端口 signed 转换对照实验](./ts-iverilog-port-coercion-signed/) | [教程](https://geek-doc.cn/eda/ts-iverilog-port-coercion-signed.html) | 日志/数据 |
| 排错案例 | [iverilog UDP 原语非法表项复现](./ts-iverilog-primitive-udp-error/) | [教程](https://geek-doc.cn/eda/ts-iverilog-primitive-udp-error.html) | 日志/数据 |
| 排错案例 | [Icarus Verilog `$readmemh` 相对路径与文件格式对照实验](./ts-iverilog-readmemh-file-missing/) | [教程](https://geek-doc.cn/eda/ts-iverilog-readmemh-file-missing.html) | 日志/数据 |
| 排错案例 | [Icarus Verilog $readmemh 数据格式错误最小复现](./ts-iverilog-readmemh-format-error/) | [教程](https://geek-doc.cn/eda/ts-iverilog-readmemh-format-error.html) | 日志/数据 |
| 排错案例 | [Icarus Verilog：reg 被原语或连续赋值驱动](./ts-iverilog-reg-driven-by-primitive/) | [教程](https://geek-doc.cn/eda/ts-iverilog-reg-driven-by-primitive.html) | 见 README |
| 排错案例 | [Icarus Verilog specify 块支持边界对照](./ts-iverilog-specify-block-ignored/) | [教程](https://geek-doc.cn/eda/ts-iverilog-specify-block-ignored.html) | 见 README |
| 排错案例 | [ts-iverilog-syntax-near-token：iverilog syntax error near token 三类触发](./ts-iverilog-syntax-near-token/) | [教程](https://geek-doc.cn/eda/ts-iverilog-syntax-near-token.html) | 日志/数据 |
| 排错案例 | [Icarus Verilog task/function 端口不匹配复现](./ts-iverilog-task-function-port-mismatch/) | [教程](https://geek-doc.cn/eda/ts-iverilog-task-function-port-mismatch.html) | 日志/数据 |
| 排错案例 | [ts-iverilog-unknown-module-type：iverilog "Unknown module type" 复现实验](./ts-iverilog-unknown-module-type/) | [教程](https://geek-doc.cn/eda/ts-iverilog-unknown-module-type.html) | 见 README |
| 排错案例 | [Icarus Verilog unknown system function 最小复现](./ts-iverilog-unknown-system-function/) | [教程](https://geek-doc.cn/eda/ts-iverilog-unknown-system-function.html) | 日志/数据 |
| 排错案例 | [Icarus Verilog vvp 日志与波形选项实验](./ts-iverilog-vvp-log-and-trace/) | [教程](https://geek-doc.cn/eda/ts-iverilog-vvp-log-and-trace.html) | 见 README |
| 排错案例 | [Magic 找不到 tech 文件：minimum 静默回退与零 DRC 规则](./ts-magic-drc-tech-file-missing/) | [教程](https://geek-doc.cn/eda/ts-magic-drc-tech-file-missing.html) | 见 README |
| 排错案例 | [nextpnr-ice40 顶层端口未在 PCF 约束](./ts-nextpnr-unconstrained-top-port/) | [教程](https://geek-doc.cn/eda/ts-nextpnr-unconstrained-top-port.html) | 见 README |
| 排错案例 | [ngspice 瞬态仿真不收敛（Transient op failed, timestep too small）](./ts-ngspice-convergence-timestep-fail/) | [教程](https://geek-doc.cn/eda/ts-ngspice-convergence-timestep-fail.html) | 见 README |
| 排错案例 | [ngspice model 卡缺失（could not find a valid modelname）](./ts-ngspice-model-card-missing/) | [教程](https://geek-doc.cn/eda/ts-ngspice-model-card-missing.html) | 见 README |
| 排错案例 | [ngspice 找不到 subcircuit 定义（unknown subckt）](./ts-ngspice-subckt-not-found/) | [教程](https://geek-doc.cn/eda/ts-ngspice-subckt-not-found.html) | 见 README |
| 排错案例 | [ngspice measure 引用不存在的向量（no such vector）](./ts-ngspice-vector-undefined-plot/) | [教程](https://geek-doc.cn/eda/ts-ngspice-vector-undefined-plot.html) | 见 README |
| 排错案例 | [OpenROAD clock_tree_synthesis 找不到 clock buffer：RSZ-0110 / CTS-0126 / CTS-0107](./ts-openroad-cts-buffer-cell-missing/) | [教程](https://geek-doc.cn/eda/ts-openroad-cts-buffer-cell-missing.html) | 见 README |
| 排错案例 | [OpenROAD detailed_route：残留 DRC、迭代预算与布线层排查](./ts-openroad-detailed-route-overflow/) | [教程](https://geek-doc.cn/eda/ts-openroad-detailed-route-overflow.html) | 见 README |
| 排错案例 | [OpenROAD initialize_floorplan 报 IFP-0002（core 面积放不下实例）](./ts-openroad-floorplan-init-fail/) | [教程](https://geek-doc.cn/eda/ts-openroad-floorplan-init-fail.html) | 见 README |
| 排错案例 | [OpenROAD read_lef 报 undefined layer（LEF 加载顺序颠倒）](./ts-openroad-lef-layer-not-found/) | [教程](https://geek-doc.cn/eda/ts-openroad-lef-layer-not-found.html) | 见 README |
| 排错案例 | [OpenROAD read_liberty 多 corner 加载：未定义场景、重复库与映射接反](./ts-openroad-liberty-corner-load-fail/) | [教程](https://geek-doc.cn/eda/ts-openroad-liberty-corner-load-fail.html) | 见 README |
| 排错案例 | [ts-opensta-clock-uncertainty](./ts-opensta-clock-uncertainty/) | [教程](https://geek-doc.cn/eda/ts-opensta-clock-uncertainty.html) | 见 README |
| 排错案例 | [ts-opensta-false-path-no-match](./ts-opensta-false-path-no-match/) | [教程](https://geek-doc.cn/eda/ts-opensta-false-path-no-match.html) | 日志/数据 |
| 排错案例 | [OpenSTA create_generated_clock 源引脚找不到（object does not exist）](./ts-opensta-generated-clock-source-missing/) | [教程](https://geek-doc.cn/eda/ts-opensta-generated-clock-source-missing.html) | 见 README |
| 排错案例 | [ts-opensta-input-delay-no-clock](./ts-opensta-input-delay-no-clock/) | [教程](https://geek-doc.cn/eda/ts-opensta-input-delay-no-clock.html) | 见 README |
| 排错案例 | [ts-opensta-liberty-not-found](./ts-opensta-liberty-not-found/) | [教程](https://geek-doc.cn/eda/ts-opensta-liberty-not-found.html) | 日志/数据 |
| 排错案例 | [OpenSTA link 找不到 cell 最小复现](./ts-opensta-link-missing-cell/) | [教程](https://geek-doc.cn/eda/ts-opensta-link-missing-cell.html) | 见 README |
| 排错案例 | [OpenSTA 最大扇出违规：最小复现与诊断对照](./ts-opensta-max-fanout-violation/) | [教程](https://geek-doc.cn/eda/ts-opensta-max-fanout-violation.html) | 日志/数据 |
| 排错案例 | [OpenSTA 最小脉宽违规：波形对照实验](./ts-opensta-min-pulse-width/) | [教程](https://geek-doc.cn/eda/ts-opensta-min-pulse-width.html) | 日志/数据 |
| 排错案例 | [OpenSTA 多 corner 漏读 Liberty：STA-1112 在 link_design 阶段失败](./ts-opensta-multicorner-lib-missing/) | [教程](https://geek-doc.cn/eda/ts-opensta-multicorner-lib-missing.html) | 见 README |
| 排错案例 | [ts-opensta-no-clock-startpoint](./ts-opensta-no-clock-startpoint/) | [教程](https://geek-doc.cn/eda/ts-opensta-no-clock-startpoint.html) | 见 README |
| 排错案例 | [OpenSTA no clocks found：缺失与错名对照实验](./ts-opensta-no-clocks-found/) | [教程](https://geek-doc.cn/eda/ts-opensta-no-clocks-found.html) | 日志/数据 |
| 排错案例 | [ts-opensta-report-unconstrained](./ts-opensta-report-unconstrained/) | [教程](https://geek-doc.cn/eda/ts-opensta-report-unconstrained.html) | 见 README |
| 排错案例 | [ts-opensta-sdc-syntax-error](./ts-opensta-sdc-syntax-error/) | [教程](https://geek-doc.cn/eda/ts-opensta-sdc-syntax-error.html) | 见 README |
| 排错案例 | [OpenSTA read_sdf 标注失败：实例路径与设计名对照实验](./ts-opensta-sdf-annotation-fail/) | [教程](https://geek-doc.cn/eda/ts-opensta-sdf-annotation-fail.html) | 日志/数据 |
| 排错案例 | [OpenSTA read_spef 报 instance not found（SPEF 层级名不匹配）](./ts-opensta-spef-read-fail/) | [教程](https://geek-doc.cn/eda/ts-opensta-spef-read-fail.html) | 见 README |
| 排错案例 | [OpenSTA 调用 PrimeTime 方言命令报 invalid command name](./ts-opensta-tcl-command-unknown/) | [教程](https://geek-doc.cn/eda/ts-opensta-tcl-command-unknown.html) | 见 README |
| 排错案例 | [ts-quartus-10028-multi-driver](./ts-quartus-10028-multi-driver/) | [教程](https://geek-doc.cn/fpga/beginner/ts-quartus-10028-multi-driver.html) | 日志/数据 |
| 排错案例 | [ts-quartus-10170-syntax](./ts-quartus-10170-syntax/) | [教程](https://geek-doc.cn/fpga/beginner/ts-quartus-10170-syntax.html) | 日志/数据 |
| 排错案例 | [ts-quartus-12006-module-not-found](./ts-quartus-12006-module-not-found/) | [教程](https://geek-doc.cn/fpga/beginner/ts-quartus-12006-module-not-found.html) | 日志/数据 |
| 排错案例 | [ts-quartus-169009-input-only-pin](./ts-quartus-169009-input-only-pin/) | [教程](https://geek-doc.cn/fpga/beginner/ts-quartus-169009-input-only-pin.html) | 日志/数据 |
| 排错案例 | [ts-quartus-169026-vccio-bank-conflict](./ts-quartus-169026-vccio-bank-conflict/) | [教程](https://geek-doc.cn/fpga/beginner/ts-quartus-169026-vccio-bank-conflict.html) | 日志/数据 |
| 排错案例 | [ts-quartus-169085-pin-unassigned](./ts-quartus-169085-pin-unassigned/) | [教程](https://geek-doc.cn/fpga/beginner/ts-quartus-169085-pin-unassigned.html) | 日志/数据 |
| 排错案例 | [ts-quartus-169216-invalid-io-standard](./ts-quartus-169216-invalid-io-standard/) | [教程](https://geek-doc.cn/fpga/beginner/ts-quartus-169216-invalid-io-standard.html) | 日志/数据 |
| 排错案例 | [ts-quartus-176310-duplicate-pin-assignment](./ts-quartus-176310-duplicate-pin-assignment/) | [教程](https://geek-doc.cn/fpga/beginner/ts-quartus-176310-duplicate-pin-assignment.html) | 日志/数据 |
| 排错案例 | [ts-quartus-sdc-auto-clock](./ts-quartus-sdc-auto-clock/) | [教程](https://geek-doc.cn/fpga/beginner/ts-quartus-sdc-auto-clock.html) | 日志/数据 |
| 排错案例 | [ts-quartus-sdc-clock-not-found](./ts-quartus-sdc-clock-not-found/) | [教程](https://geek-doc.cn/fpga/beginner/ts-quartus-sdc-clock-not-found.html) | 日志/数据 |
| 排错案例 | [ts-questa-vlog-syntax-near](./ts-questa-vlog-syntax-near/) | [教程](https://geek-doc.cn/fpga/beginner/ts-questa-vlog-syntax-near.html) | 日志/数据 |
| 排错案例 | [ts-verilator-blkseq-blocking-sequential：Verilator BLKSEQ 告警复现](./ts-verilator-blkseq-blocking-sequential/) | [教程](https://geek-doc.cn/eda/ts-verilator-blkseq-blocking-sequential.html) | 日志/数据 + 图/波形 |
| 排错案例 | [Verilator verilate 通过但 make 阶段编译失败](./ts-verilator-cxx-build-failure/) | [教程](https://geek-doc.cn/eda/ts-verilator-cxx-build-failure.html) | 见 README |
| 排错案例 | [Verilator DPI-C 原型不匹配报错链](./ts-verilator-dpi-prototype-mismatch/) | [教程](https://geek-doc.cn/eda/ts-verilator-dpi-prototype-mismatch.html) | 见 README |
| 排错案例 | [ts-verilator-multidriven-MULTIDRIVEN：Verilator MULTIDRIVEN 告警复现](./ts-verilator-multidriven-MULTIDRIVEN/) | [教程](https://geek-doc.cn/eda/ts-verilator-multidriven-MULTIDRIVEN.html) | 日志/数据 |
| 排错案例 | [Verilator 找不到 SV package（PKGNODECL）](./ts-verilator-package-import-not-found/) | [教程](https://geek-doc.cn/eda/ts-verilator-package-import-not-found.html) | 见 README |
| 排错案例 | [ts-verilator-timing-delay-unsupported](./ts-verilator-timing-delay-unsupported/) | [教程](https://geek-doc.cn/eda/ts-verilator-timing-delay-unsupported.html) | 见 README |
| 排错案例 | [ts-verilator-undriven-UNDRIVEN：Verilator UNDRIVEN 告警复现](./ts-verilator-undriven-UNDRIVEN/) | [教程](https://geek-doc.cn/eda/ts-verilator-undriven-UNDRIVEN.html) | 日志/数据 |
| 排错案例 | [ts-verilator-unoptflat-circular-logic](./ts-verilator-unoptflat-circular-logic/) | [教程](https://geek-doc.cn/eda/ts-verilator-unoptflat-circular-logic.html) | 日志/数据 |
| 排错案例 | [ts-verilator-unusedsignal-UNUSED：Verilator UNUSEDSIGNAL/UNUSED 告警复现](./ts-verilator-unusedsignal-UNUSED/) | [教程](https://geek-doc.cn/eda/ts-verilator-unusedsignal-UNUSED.html) | 日志/数据 |
| 排错案例 | [Verilator USERWARN 与 USERERROR 最小复现](./ts-verilator-userwarn-usererror/) | [教程](https://geek-doc.cn/eda/ts-verilator-userwarn-usererror.html) | 见 README |
| 排错案例 | [Verilator ALWCOMBORDER 最小复现](./ts-verilator-warn-alwcomborder/) | [教程](https://geek-doc.cn/eda/ts-verilator-warn-alwcomborder.html) | 见 README |
| 排错案例 | [Verilator ASCRANGE 升序位选最小复现](./ts-verilator-warn-ascrange/) | [教程](https://geek-doc.cn/eda/ts-verilator-warn-ascrange.html) | 见 README |
| 排错案例 | [Verilator CONTASSREG 最小复现](./ts-verilator-warn-contassreg/) | [教程](https://geek-doc.cn/eda/ts-verilator-warn-contassreg.html) | 日志/数据 |
| 排错案例 | [Verilator DEFPARAM 最小复现](./ts-verilator-warn-defparam/) | [教程](https://geek-doc.cn/eda/ts-verilator-warn-defparam.html) | 见 README |
| 排错案例 | [Verilator EOFNEWLINE 最小复现](./ts-verilator-warn-eofnewline/) | [教程](https://geek-doc.cn/eda/ts-verilator-warn-eofnewline.html) | 见 README |
| 排错案例 | [Verilator GENUNNAMED 未命名 generate 复现](./ts-verilator-warn-genunnamed/) | [教程](https://geek-doc.cn/eda/ts-verilator-warn-genunnamed.html) | 见 README |
| 排错案例 | [Verilator IMPLICITSTATIC 最小复现](./ts-verilator-warn-implicitstatic/) | [教程](https://geek-doc.cn/eda/ts-verilator-warn-implicitstatic.html) | 见 README |
| 排错案例 | [Verilator MODDUP 同名模块重复定义复现](./ts-verilator-warn-moddup/) | [教程](https://geek-doc.cn/eda/ts-verilator-warn-moddup.html) | 见 README |
| 排错案例 | [Verilator MULTITOP 最小复现](./ts-verilator-warn-multitop/) | [教程](https://geek-doc.cn/eda/ts-verilator-warn-multitop.html) | 见 README |
| 排错案例 | [Verilator NEEDTIMINGOPT 延时处理选项对照](./ts-verilator-warn-needtimingopt/) | [教程](https://geek-doc.cn/eda/ts-verilator-warn-needtimingopt.html) | 日志/数据 |
| 排错案例 | [Verilator PINCONNECTEMPTY 最小复现](./ts-verilator-warn-pinconnectempty/) | [教程](https://geek-doc.cn/eda/ts-verilator-warn-pinconnectempty.html) | 日志/数据 |
| 排错案例 | [Verilator PINNOCONNECT 复现实验](./ts-verilator-warn-pinnoconnect/) | [教程](https://geek-doc.cn/eda/ts-verilator-warn-pinnoconnect.html) | 见 README |
| 排错案例 | [Verilator PROCASSWIRE 最小复现](./ts-verilator-warn-procasswire/) | [教程](https://geek-doc.cn/eda/ts-verilator-warn-procasswire.html) | 日志/数据 |
| 排错案例 | [Verilator REDEFMACRO 最小复现](./ts-verilator-warn-redefmacro/) | [教程](https://geek-doc.cn/eda/ts-verilator-warn-redefmacro.html) | 日志/数据 |
| 排错案例 | [Verilator TIMESCALEMOD 最小复现](./ts-verilator-warn-timescalemod/) | [教程](https://geek-doc.cn/eda/ts-verilator-warn-timescalemod.html) | 日志/数据 |
| 排错案例 | [Verilator UNOPTTHREADS 最小复现](./ts-verilator-warn-unoptthreads/) | [教程](https://geek-doc.cn/eda/ts-verilator-warn-unoptthreads.html) | 见 README |
| 排错案例 | [Verilator UNSIGNED 混合符号比较复现](./ts-verilator-warn-unsigned/) | [教程](https://geek-doc.cn/eda/ts-verilator-warn-unsigned.html) | 日志/数据 |
| 排错案例 | [Verilator WAITCONST 常量等待最小复现](./ts-verilator-warn-waitconst/) | [教程](https://geek-doc.cn/eda/ts-verilator-warn-waitconst.html) | 见 README |
| 排错案例 | [Verilator WIDTHCONCAT 最小复现](./ts-verilator-warn-widthconcat/) | [教程](https://geek-doc.cn/eda/ts-verilator-warn-widthconcat.html) | 见 README |
| 排错案例 | [Verilator WIDTHEXPAND 零扩展与符号扩展对照](./ts-verilator-warn-widthexpand/) | [教程](https://geek-doc.cn/eda/ts-verilator-warn-widthexpand.html) | 日志/数据 |
| 排错案例 | [Verilator WIDTHTRUNC 最小复现](./ts-verilator-warn-widthtrunc/) | [教程](https://geek-doc.cn/eda/ts-verilator-warn-widthtrunc.html) | 日志/数据 |
| 排错案例 | [Verilator --Werror 与 LATCH 告警的致命升级](./ts-verilator-werror-fatal/) | [教程](https://geek-doc.cn/eda/ts-verilator-werror-fatal.html) | 见 README |
| 排错案例 | [ts-vivado-drc-bivc-1-vcco-conflict](./ts-vivado-drc-bivc-1-vcco-conflict/) | [教程](https://geek-doc.cn/fpga/beginner/ts-vivado-drc-bivc-1-vcco-conflict.html) | 日志/数据 |
| 排错案例 | [ts-vivado-place-30-640-ff-overflow](./ts-vivado-place-30-640-ff-overflow/) | [教程](https://geek-doc.cn/eda/ts-vivado-place-30-640-ff-overflow.html) | 日志/数据 |
| 排错案例 | [ts-vivado-synth-8-2715-syntax-error](./ts-vivado-synth-8-2715-syntax-error/) | [教程](https://geek-doc.cn/eda/ts-vivado-synth-8-2715-syntax-error.html) | 日志/数据 |
| 排错案例 | [ts-vivado-synth-8-327-case-latch](./ts-vivado-synth-8-327-case-latch/) | [教程](https://geek-doc.cn/eda/ts-vivado-synth-8-327-case-latch.html) | 日志/数据 |
| 排错案例 | [ts-vivado-synth-8-3352-multi-driven-net](./ts-vivado-synth-8-3352-multi-driven-net/) | [教程](https://geek-doc.cn/eda/ts-vivado-synth-8-3352-multi-driven-net.html) | 日志/数据 |
| 排错案例 | [ts-vivado-synth-8-439-module-not-found](./ts-vivado-synth-8-439-module-not-found/) | [教程](https://geek-doc.cn/eda/ts-vivado-synth-8-439-module-not-found.html) | 日志/数据 |
| 排错案例 | [ts-vivado-timing-wns-pipeline — 长组合逻辑时序违例与流水化修复对照](./ts-vivado-timing-wns-pipeline/) | [教程](https://geek-doc.cn/eda/ts-vivado-timing-wns-pipeline.html) | 日志/数据 |
| 排错案例 | [ts-vivado-xdc-clock-groups-async](./ts-vivado-xdc-clock-groups-async/) | [教程](https://geek-doc.cn/fpga/beginner/ts-vivado-xdc-clock-groups-async.html) | 日志/数据 |
| 排错案例 | [ts-vivado-xdc-constraint-order](./ts-vivado-xdc-constraint-order/) | [教程](https://geek-doc.cn/fpga/beginner/ts-vivado-xdc-constraint-order.html) | 日志/数据 |
| 排错案例 | [ts-vivado-xdc-create-clock-missing](./ts-vivado-xdc-create-clock-missing/) | [教程](https://geek-doc.cn/eda/ts-vivado-xdc-create-clock-missing.html) | 日志/数据 |
| 排错案例 | [ts-vivado-xdc-duplicate-clock](./ts-vivado-xdc-duplicate-clock/) | [教程](https://geek-doc.cn/fpga/beginner/ts-vivado-xdc-duplicate-clock.html) | 日志/数据 |
| 排错案例 | [ts-vivado-xdc-false-path-misuse](./ts-vivado-xdc-false-path-misuse/) | [教程](https://geek-doc.cn/fpga/beginner/ts-vivado-xdc-false-path-misuse.html) | 日志/数据 |
| 排错案例 | [ts-vivado-xdc-generated-clock-missing](./ts-vivado-xdc-generated-clock-missing/) | [教程](https://geek-doc.cn/fpga/beginner/ts-vivado-xdc-generated-clock-missing.html) | 日志/数据 |
| 排错案例 | [ts-vivado-xdc-input-delay-no-clock](./ts-vivado-xdc-input-delay-no-clock/) | [教程](https://geek-doc.cn/fpga/beginner/ts-vivado-xdc-input-delay-no-clock.html) | 日志/数据 |
| 排错案例 | [ts-vivado-xdc-invalid-package-pin](./ts-vivado-xdc-invalid-package-pin/) | [教程](https://geek-doc.cn/fpga/beginner/ts-vivado-xdc-invalid-package-pin.html) | 日志/数据 |
| 排错案例 | [ts-vivado-xdc-multicycle-path](./ts-vivado-xdc-multicycle-path/) | [教程](https://geek-doc.cn/fpga/beginner/ts-vivado-xdc-multicycle-path.html) | 日志/数据 |
| 排错案例 | [XSim 43-3985：非法 xelab 选项与旧快照续跑对照](./ts-xsim-43-3985-unrecognised-option/) | [教程](https://geek-doc.cn/eda/ts-xsim-43-3985-unrecognised-option.html) | 日志/数据 + 图/波形 |
| 排错案例 | [XSim 43-4316 输入文件找不到复现](./ts-xsim-43-4316-input-file-not-found/) | [教程](https://geek-doc.cn/eda/ts-xsim-43-4316-input-file-not-found.html) | 日志/数据 |
| 排错案例 | [ts-xsim-assertion-failure](./ts-xsim-assertion-failure/) | [教程](https://geek-doc.cn/eda/ts-xsim-assertion-failure.html) | 日志/数据 |
| 排错案例 | [ts-xsim-elab-module-not-found — XSim elaboration 找不到模块的报错与修复对照](./ts-xsim-elab-module-not-found/) | [教程](https://geek-doc.cn/eda/ts-xsim-elab-module-not-found.html) | 日志/数据 |
| 排错案例 | [ts-xsim-elab-timescale — xelab 报「模块缺 timescale」复现与修复](./ts-xsim-elab-timescale/) | [教程](https://geek-doc.cn/fpga/beginner/ts-xsim-elab-timescale.html) | 日志/数据 |
| 排错案例 | [ts-xsim-glbl-missing](./ts-xsim-glbl-missing/) | [教程](https://geek-doc.cn/fpga/beginner/ts-xsim-glbl-missing.html) | 日志/数据 |
| 排错案例 | [ts-xsim-no-finish-run-all-hang](./ts-xsim-no-finish-run-all-hang/) | [教程](https://geek-doc.cn/fpga/beginner/ts-xsim-no-finish-run-all-hang.html) | 日志/数据 |
| 排错案例 | [ts-xsim-sdf-annotation-fail](./ts-xsim-sdf-annotation-fail/) | [教程](https://geek-doc.cn/fpga/beginner/ts-xsim-sdf-annotation-fail.html) | 日志/数据 |
| 排错案例 | [ts-xsim-stale-snapshot-no-rebuild](./ts-xsim-stale-snapshot-no-rebuild/) | [教程](https://geek-doc.cn/fpga/beginner/ts-xsim-stale-snapshot-no-rebuild.html) | 日志/数据 |
| 排错案例 | [ts-xsim-tclbatch-invalid-command](./ts-xsim-tclbatch-invalid-command/) | [教程](https://geek-doc.cn/fpga/beginner/ts-xsim-tclbatch-invalid-command.html) | 日志/数据 |
| 排错案例 | [ts-xsim-timescale-precision-rounding — XSim 时间精度取整的无告警行为对照](./ts-xsim-timescale-precision-rounding/) | [教程](https://geek-doc.cn/eda/ts-xsim-timescale-precision-rounding.html) | 日志/数据 |
| 排错案例 | [ts-xsim-vcd-export-error — XSim 批处理导出 VCD 的报错与修复对照](./ts-xsim-vcd-export-error/) | [教程](https://geek-doc.cn/eda/ts-xsim-vcd-export-error.html) | 日志/数据 + 图/波形 |
| 排错案例 | [ts-xsim-vrfc-10-1412-syntax-error](./ts-xsim-vrfc-10-1412-syntax-error/) | [教程](https://geek-doc.cn/fpga/beginner/ts-xsim-vrfc-10-1412-syntax-error.html) | 日志/数据 |
| 排错案例 | [ts-xsim-vrfc-10-2071-implicit-net-redeclare](./ts-xsim-vrfc-10-2071-implicit-net-redeclare/) | [教程](https://geek-doc.cn/fpga/beginner/ts-xsim-vrfc-10-2071-implicit-net-redeclare.html) | 日志/数据 |
| 排错案例 | [XSim VRFC 10-552 匿名顺序块声明复现](./ts-xsim-vrfc-10-552-unnamed-block-declaration/) | [教程](https://geek-doc.cn/eda/ts-xsim-vrfc-10-552-unnamed-block-declaration.html) | 日志/数据 |
| 排错案例 | [ts-xsim-vrfc-10-91-hierarchical-name](./ts-xsim-vrfc-10-91-hierarchical-name/) | [教程](https://geek-doc.cn/fpga/beginner/ts-xsim-vrfc-10-91-hierarchical-name.html) | 日志/数据 |
| 排错案例 | [ts-xsim-wave-invalid-command — XSim 报 `invalid command name "wave"`](./ts-xsim-wave-invalid-command/) | [教程](https://geek-doc.cn/fpga/beginner/ts-xsim-wave-invalid-command.html) | 日志/数据 |
| 排错案例 | [ts-xsim-x-propagation-hang](./ts-xsim-x-propagation-hang/) | [教程](https://geek-doc.cn/eda/ts-xsim-x-propagation-hang.html) | 日志/数据 |
| 排错案例 | [Yosys 普通读取与 formal 模式下的断言对照](./ts-yosys-assertion-ignored/) | [教程](https://geek-doc.cn/eda/ts-yosys-assertion-ignored.html) | 见 README |
| 排错案例 | [Yosys 未知模块与显式黑盒对照实验](./ts-yosys-blackbox-cell-unknown/) | [教程](https://geek-doc.cn/eda/ts-yosys-blackbox-cell-unknown.html) | 日志/数据 |
| 排错案例 | [ts-yosys-cant-open-input-file：yosys Cant open input file 复现](./ts-yosys-cant-open-input-file/) | [教程](https://geek-doc.cn/eda/ts-yosys-cant-open-input-file.html) | 日志/数据 |
| 排错案例 | [Yosys chparam 覆盖不存在的参数](./ts-yosys-chparam-override-fail/) | [教程](https://geek-doc.cn/eda/ts-yosys-chparam-override-fail.html) | 见 README |
| 排错案例 | [Yosys defparam 层次参数覆盖复现](./ts-yosys-defparam-not-supported/) | [教程](https://geek-doc.cn/eda/ts-yosys-defparam-not-supported.html) | 日志/数据 |
| 排错案例 | [Yosys 优化后模块被清空或移除](./ts-yosys-design-empty-after-opt/) | [教程](https://geek-doc.cn/eda/ts-yosys-design-empty-after-opt.html) | 见 README |
| 排错案例 | [Yosys 模块重复定义最小复现](./ts-yosys-duplicate-module-definition/) | [教程](https://geek-doc.cn/eda/ts-yosys-duplicate-module-definition.html) | 日志/数据 |
| 排错案例 | [Yosys ECP5 BRAM 推断对照实验](./ts-yosys-ecp5-bram-inference/) | [教程](https://geek-doc.cn/eda/ts-yosys-ecp5-bram-inference.html) | 见 README |
| 排错案例 | [Yosys FSM 提取对照实验](./ts-yosys-fsm-extract-fail/) | [教程](https://geek-doc.cn/eda/ts-yosys-fsm-extract-fail.html) | 见 README |
| 排错案例 | [Yosys generate 作用域名称对照实验](./ts-yosys-generate-scope-name/) | [教程](https://geek-doc.cn/eda/ts-yosys-generate-scope-name.html) | 见 README |
| 排错案例 | [Yosys iCE40 SB_IO 推断与显式例化对照](./ts-yosys-ice40-sb-io-inference/) | [教程](https://geek-doc.cn/eda/ts-yosys-ice40-sb-io-inference.html) | 日志/数据 |
| 排错案例 | [Yosys SystemVerilog interface 最小复现](./ts-yosys-interface-unsupported/) | [教程](https://geek-doc.cn/eda/ts-yosys-interface-unsupported.html) | 见 README |
| 排错案例 | [Yosys JSON 网表回读实验](./ts-yosys-json-write-read-back/) | [教程](https://geek-doc.cn/eda/ts-yosys-json-write-read-back.html) | 见 README |
| 排错案例 | [Yosys memory_map 展开对照实验](./ts-yosys-memory-replaced-by-registers/) | [教程](https://geek-doc.cn/eda/ts-yosys-memory-replaced-by-registers.html) | 日志/数据 |
| 排错案例 | [ts-yosys-multiple-clocks-always](./ts-yosys-multiple-clocks-always/) | [教程](https://geek-doc.cn/eda/ts-yosys-multiple-clocks-always.html) | 日志/数据 |
| 排错案例 | [Yosys 字符串参数静默转换复现](./ts-yosys-parameter-type-mismatch/) | [教程](https://geek-doc.cn/eda/ts-yosys-parameter-type-mismatch.html) | 日志/数据 |
| 排错案例 | [Yosys read_json 解析损坏 JSON 网表](./ts-yosys-read-json-parse-error/) | [教程](https://geek-doc.cn/eda/ts-yosys-read-json-parse-error.html) | 见 README |
| 排错案例 | [Yosys read_liberty 解析报错最小复现](./ts-yosys-read-liberty-error/) | [教程](https://geek-doc.cn/eda/ts-yosys-read-liberty-error.html) | 见 README |
| 排错案例 | [Yosys `read_verilog -sv` 不支持 package/import 最小复现](./ts-yosys-read-verilog-sv-unsupported/) | [教程](https://geek-doc.cn/eda/ts-yosys-read-verilog-sv-unsupported.html) | 日志/数据 |
| 排错案例 | [Yosys select 匹配不到对象的空选择集问题](./ts-yosys-select-no-match/) | [教程](https://geek-doc.cn/eda/ts-yosys-select-no-match.html) | 见 README |
| 排错案例 | [ts-yosys-techmap-loop](./ts-yosys-techmap-loop/) | [教程](https://geek-doc.cn/eda/ts-yosys-techmap-loop.html) | 日志/数据 |
| 数字设计实验 | [exp-async-fifo-cocotb-verify](./exp-async-fifo-cocotb-verify/) | [教程](https://geek-doc.cn/chip-design/intermediate/exp-async-fifo-cocotb-verify.html) | 见 README |
| 数字设计实验 | [exp-async-fifo-depth-burst-calc](./exp-async-fifo-depth-burst-calc/) | [教程](https://geek-doc.cn/chip-design/intermediate/exp-async-fifo-depth-burst-calc.html) | 见 README |
| 数字设计实验 | [exp-axi-lite-slave-cocotb](./exp-axi-lite-slave-cocotb/) | [教程](https://geek-doc.cn/chip-design/intermediate/exp-axi-lite-slave-cocotb.html) | 见 README |
| 数字设计实验 | [exp-clock-gating-yosys-compare](./exp-clock-gating-yosys-compare/) | [教程](https://geek-doc.cn/chip-design/intermediate/exp-clock-gating-yosys-compare.html) | 见 README |
| 数字设计实验 | [exp-cocotb-minimal-testbench](./exp-cocotb-minimal-testbench/) | [教程](https://geek-doc.cn/eda-lab/sim/exp-cocotb-minimal-testbench.html) | 见 README |
| 数字设计实验 | [exp-fsm-encoding-yosys](./exp-fsm-encoding-yosys/) | [教程](https://geek-doc.cn/chip-design/intermediate/exp-fsm-encoding-yosys.html) | 见 README |
| 数字设计实验 | [exp-makefile-eda-project-layout](./exp-makefile-eda-project-layout/) | [教程](https://geek-doc.cn/eda-lab/sim/exp-makefile-eda-project-layout.html) | 见 README |
| 数字设计实验 | [exp-multibit-cdc-glitch](./exp-multibit-cdc-glitch/) | [教程](https://geek-doc.cn/chip-design/intermediate/exp-multibit-cdc-glitch.html) | 见 README |
| 数字设计实验 | [exp-openlane-small-sky130-report](./exp-openlane-small-sky130-report/) | [教程](https://geek-doc.cn/eda-lab/backend/exp-openlane-small-sky130-report.html) | 日志/数据 |
| 数字设计实验 | [exp-reg-map-markdown-autogen](./exp-reg-map-markdown-autogen/) | [教程](https://geek-doc.cn/chip-design/intermediate/exp-reg-map-markdown-autogen.html) | 见 README |
| 数字设计实验 | [exp-round-robin-arbiter-sim](./exp-round-robin-arbiter-sim/) | [教程](https://geek-doc.cn/chip-design/beginner/exp-round-robin-arbiter-sim.html) | 见 README |
| 数字设计实验 | [exp-sync-fifo-verilog-iverilog](./exp-sync-fifo-verilog-iverilog/) | [教程](https://geek-doc.cn/chip-design/beginner/exp-sync-fifo-verilog-iverilog.html) | 见 README |
| 数字设计实验 | [exp-tcl-scripting-yosys-openroad](./exp-tcl-scripting-yosys-openroad/) | [教程](https://geek-doc.cn/eda-lab/synth/exp-tcl-scripting-yosys-openroad.html) | 见 README |
| 数字设计实验 | [exp-two-flop-synchronizer-mtf](./exp-two-flop-synchronizer-mtf/) | [教程](https://geek-doc.cn/chip-design/beginner/exp-two-flop-synchronizer-mtf.html) | 见 README |
| 数字设计实验 | [exp-valid-ready-handshake-wave](./exp-valid-ready-handshake-wave/) | [教程](https://geek-doc.cn/chip-design/beginner/exp-valid-ready-handshake-wave.html) | 见 README |
| 数字设计实验 | [exp-verilator-lint-error-matrix](./exp-verilator-lint-error-matrix/) | [教程](https://geek-doc.cn/chip-design/beginner/exp-verilator-lint-error-matrix.html) | 见 README |
| 数字设计实验 | [exp-waveform-png-gtkwave-surfer](./exp-waveform-png-gtkwave-surfer/) | [教程](https://geek-doc.cn/eda-lab/wave/exp-waveform-png-gtkwave-surfer.html) | 见 README |
| 数字设计实验 | [exp-yosys-verilator-quickstart](./exp-yosys-verilator-quickstart/) | [教程](https://geek-doc.cn/eda-lab/sim/exp-yosys-verilator-quickstart.html) | 见 README |
| 芯片参考与器件实验 | [74HC138 使能与地址组合穷举仿真](./chip-ref-74hc138/) | [教程](https://geek-doc.cn/chip-design/chip-ref/74hc138.html) | 日志/数据 |
| 芯片参考与器件实验 | [74HC595 移位、锁存、三态与清零行为仿真](./chip-ref-74hc595/) | [教程](https://geek-doc.cn/chip-design/chip-ref/74hc595.html) | 日志/数据 |
| 芯片参考与器件实验 | [chip-ref-ams1117：LTspice dropout 临界与负载瞬态实测](./chip-ref-ams1117/) | [教程](https://geek-doc.cn/chip-design/chip-ref/ams1117-3-3.html) | 日志/数据 |
| 芯片参考与器件实验 | [chip-ref-ams1117-5-0：AMS1117 固定 5V 版 dropout 扫描与 12V 负载瞬态实测](./chip-ref-ams1117-5-0/) | [教程](https://geek-doc.cn/chip-design/chip-ref/ams1117-5-0.html) | 日志/数据 |
| 芯片参考与器件实验 | [chip-ref-ams1117-adj：AMS1117-ADJ 分压配比与 1.25V 基准实测](./chip-ref-ams1117-adj/) | [教程](https://geek-doc.cn/chip-design/chip-ref/ams1117-adj.html) | 日志/数据 |
| 芯片参考与器件实验 | [chip-ref-atmega328p：XSim 复现 USART 波特率发生器实测](./chip-ref-atmega328p/) | [教程](https://geek-doc.cn/chip-design/chip-ref/atmega328p.html) | 日志/数据 |
| 芯片参考与器件实验 | [chip-ref-attiny85：XSim 实测内部 RC 振荡器与 OSCCAL 校准对软件 UART 波特率的影响](./chip-ref-attiny85/) | [教程](https://geek-doc.cn/chip-design/chip-ref/attiny85.html) | 日志/数据 |
| 芯片参考与器件实验 | [CD4017 十进制计数器行为仿真](./chip-ref-cd4017/) | [教程](https://geek-doc.cn/chip-design/chip-ref/cd4017.html) | 日志/数据 |
| 芯片参考与器件实验 | [chip-ref-ch32v003：XSim 实测内部 HSI 精度与 BRR 量化对 USART 波特率的影响](./chip-ref-ch32v003/) | [教程](https://geek-doc.cn/chip-design/chip-ref/ch32v003.html) | 日志/数据 |
| 芯片参考与器件实验 | [chip-ref-ch340g：XSim 实测 UART 波特率误差失效边界](./chip-ref-ch340g/) | [教程](https://geek-doc.cn/chip-design/chip-ref/ch340g.html) | 日志/数据 |
| 芯片参考与器件实验 | [chip-ref-cp2102：XSim 实测 UART 链路预算——接收架构、帧间隔与失效归因](./chip-ref-cp2102/) | [教程](https://geek-doc.cn/chip-design/chip-ref/cp2102.html) | 日志/数据 |
| 芯片参考与器件实验 | [chip-ref-ds3231：XSim 实测 I2C RTC 从机寄存器语义（地址应答、指针自增、BCD 走时）](./chip-ref-ds3231/) | [教程](https://geek-doc.cn/chip-design/chip-ref/ds3231.html) | 日志/数据 |
| 芯片参考与器件实验 | [chip-ref-esp32-wroom-32：XSim 复现 80MHz 小数分频 UART 双档实测](./chip-ref-esp32-wroom-32/) | [教程](https://geek-doc.cn/chip-design/chip-ref/esp32-wroom-32.html) | 日志/数据 |
| 芯片参考与器件实验 | [chip-ref-esp8266-01s：XSim 实测整数分频对 ESP8266 UART 波特率的影响](./chip-ref-esp8266-01s/) | [教程](https://geek-doc.cn/chip-design/chip-ref/esp8266-01s.html) | 日志/数据 |
| 芯片参考与器件实验 | [chip-ref-lm2596：LTspice buck 功率级输出纹波实测](./chip-ref-lm2596/) | [教程](https://geek-doc.cn/chip-design/chip-ref/lm2596.html) | 日志/数据 |
| 芯片参考与器件实验 | [chip-ref-lm317：LM317 可调稳压器分压步进与最小负载设计核对](./chip-ref-lm317/) | [教程](https://geek-doc.cn/chip-design/chip-ref/lm317.html) | 日志/数据 |
| 芯片参考与器件实验 | [chip-ref-lm324：LM324 四通道失调预算与单电源轨到轨摆幅实测](./chip-ref-lm324/) | [教程](https://geek-doc.cn/chip-design/chip-ref/lm324.html) | 日志/数据 |
| 芯片参考与器件实验 | [chip-ref-lm358：LTspice 反相放大增益与单电源削顶实测](./chip-ref-lm358/) | [教程](https://geek-doc.cn/chip-design/chip-ref/lm358.html) | 日志/数据 |
| 芯片参考与器件实验 | [chip-ref-lm393：LM393 开漏比较器阈值翻转、上拉电阻选型与窗口检测实测](./chip-ref-lm393/) | [教程](https://geek-doc.cn/chip-design/chip-ref/lm393.html) | 日志/数据 |
| 芯片参考与器件实验 | [chip-ref-lm7805：LM7805 输入扫描与 12V 负载瞬态、热账实测](./chip-ref-lm7805/) | [教程](https://geek-doc.cn/chip-design/chip-ref/lm7805.html) | 日志/数据 |
| 芯片参考与器件实验 | [MAX485 半双工收发器行为仿真](./chip-ref-max485/) | [教程](https://geek-doc.cn/chip-design/chip-ref/max485.html) | 日志/数据 |
| 芯片参考与器件实验 | [chip-ref-mp1584：MP1584 高频降压纹波与 150k/1.5MHz 频率对照实测](./chip-ref-mp1584/) | [教程](https://geek-doc.cn/chip-design/chip-ref/mp1584.html) | 日志/数据 |
| 芯片参考与器件实验 | [MP2307DN：12V 转 5V 同步 buck 接线与功率级仿真](./chip-ref-mp2307/) | [教程](https://geek-doc.cn/chip-design/chip-ref/mp2307.html) | 日志/数据 |
| 芯片参考与器件实验 | [chip-ref-mt3608：MT3608 升压模块 3.7V→5V 纹波、负载步进与开关电流裕量实测](./chip-ref-mt3608/) | [教程](https://geek-doc.cn/chip-design/chip-ref/mt3608.html) | 日志/数据 |
| 芯片参考与器件实验 | [chip-ref-ne555：LTspice 非稳态振荡频率/占空比实测](./chip-ref-ne555/) | [教程](https://geek-doc.cn/chip-design/chip-ref/ne555.html) | 日志/数据 |
| 芯片参考与器件实验 | [chip-ref-stm32f103c8t6：XSim 复现 USART 波特率发生器双 APB 域实测](./chip-ref-stm32f103c8t6/) | [教程](https://geek-doc.cn/chip-design/chip-ref/stm32f103c8t6.html) | 日志/数据 |
| 芯片参考与器件实验 | [chip-ref-stm32f407vet6：XSim 实测 PLL 约束枚举与 168MHz 频计验证](./chip-ref-stm32f407vet6/) | [教程](https://geek-doc.cn/chip-design/chip-ref/stm32f407vet6.html) | 日志/数据 |
| 芯片参考与器件实验 | [chip-ref-tl431：TL431 并联稳压器 1mA 工作电流边界与可调分压负载能力实测](./chip-ref-tl431/) | [教程](https://geek-doc.cn/chip-design/chip-ref/tl431.html) | 日志/数据 |
| 芯片参考与器件实验 | [chip-ref-tp4056：LTspice CC/CV 充电全程实测](./chip-ref-tp4056/) | [教程](https://geek-doc.cn/chip-design/chip-ref/tp4056.html) | 日志/数据 |
| 芯片参考与器件实验 | [chip-ref-uln2003：ULN2003 达林顿驱动阵列输入阈值、阻性 Vce(sat) 与感性续流实测](./chip-ref-uln2003/) | [教程](https://geek-doc.cn/chip-design/chip-ref/uln2003.html) | 日志/数据 |
| 芯片参考与器件实验 | [chip-ref-xl4015：XL4015 降压模块 CCM 纹波、负载步进与限流裕量实测](./chip-ref-xl4015/) | [教程](https://geek-doc.cn/chip-design/chip-ref/xl4015.html) | 日志/数据 |
| 性能剖析 | [忙等待 vs 睡眠调度（busy-wait-vs-sleep）](./busy-wait-vs-sleep/) | [教程](https://geek-doc.cn/concepts/latency/low-latency-patterns.html) | 日志/数据 |
| 性能剖析 | [跨 NUMA 节点内存访问开销（numa-access）](./numa-access/) | [教程](https://geek-doc.cn/concepts/cpu/numa-optimization.html) | 日志/数据 |
| 性能剖析 | [SPSC / SPMC / MPSC / MPMC 消息队列基准（spsc-mpsc-queue）](./spsc-mpsc-queue/) | [教程](https://geek-doc.cn/concepts/latency/spsc-mpsc-queue.html) | 日志/数据 |
| 验证方法学 | [sby-engine-solver-missing](./sby-engine-solver-missing/) | [教程](https://geek-doc.cn/eda/ts-sby-engine-solver-missing.html) | 见 README |
| 验证方法学 | [sby-smtbmc-timeout](./sby-smtbmc-timeout/) | [教程](https://geek-doc.cn/eda/ts-sby-smtbmc-timeout.html) | 见 README |
| 验证方法学 | [SVA 断言入门：req/ack 协议的形式验证（sva-assertion-basics-sby）](./sva-assertion-basics-sby/) | [教程](https://geek-doc.cn/chip-design/verification/sva-assertion-basics-sby.html) | output/ |
| 验证方法学 | [用 SVA 给 AXI-Lite slave 做形式检查（sva-check-axi-lite-sby）](./sva-check-axi-lite-sby/) | [教程](https://geek-doc.cn/chip-design/verification/sva-check-axi-lite-sby.html) | output/ |
| 综合实验 | [AXI4 时序逐拍走查（axi4-timing-waveform-walkthrough）](./axi4-timing-waveform-walkthrough/) | [教程](https://geek-doc.cn/chip-design/intermediate/axi4-timing-waveform-walkthrough.html) | output/ |
| 综合实验 | [偏置电阻温度系数与自偏置电流漂移（Sky130 ngspice）](./bias-resistor-tempco-current-drift/) | [教程](https://geek-doc.cn/chip-design/intermediate/bias-resistor-tempco-current-drift.html) | 日志/数据 |
| 综合实验 | [ccache direct 与 preprocessor 模式对照实验（Verilator 生成头场景）](./ccache-direct-vs-preprocessor-verilator/) | [教程](https://geek-doc.cn/concepts/cpp-perf/ccache-direct-vs-preprocessor-verilator.html) | 日志/数据 |
| 综合实验 | [CMake RelWithDebInfo 与断言可见性实验](./cmake-relwithdebinfo-assert-simulation/) | [教程](https://geek-doc.cn/concepts/cpp-perf/cmake-relwithdebinfo-assert-simulation.html) | 日志/数据 |
| 综合实验 | [codex-agents-md-nested-rules — 多级 AGENTS.md 嵌套优先级实测](./codex-agents-md-nested-rules/) | [教程](https://geek-doc.cn/ai-tools/codex/codex-agents-md-nested-rules.html) | 日志/数据 |
| 综合实验 | [Codex config.toml 八字段探针](./codex-config-toml-fields/) | [教程](https://geek-doc.cn/ai-tools/codex/codex-config-toml-fields.html) | output/ |
| 综合实验 | [Codex filesystem MCP 最小复现](./codex-mcp-setup-practice/) | [教程](https://geek-doc.cn/ai-tools/codex/codex-mcp-setup-practice.html) | 见 README |
| 综合实验 | [codex-sandbox-approval-matrix — Codex 沙箱模式与审批策略组合矩阵](./codex-sandbox-approval-matrix/) | [教程](https://geek-doc.cn/ai-tools/codex/codex-sandbox-approval-matrix.html) | 日志/数据 |
| 综合实验 | [Verilator 覆盖率：行覆盖与翻转覆盖（coverage-types-verilator）](./coverage-types-verilator/) | [教程](https://geek-doc.cn/chip-design/verification/coverage-types-verilator.html) | output/ |
| 综合实验 | [arena 内存池（bump allocator）对照基准](./cpp-arena-pool-allocator-benchmark/) | [教程](https://geek-doc.cn/concepts/cpp-perf/cpp-arena-pool-allocator-benchmark.html) | 日志/数据 |
| 综合实验 | [ASan / TSan / UBSan 运行时开销：同一工作负载的五构建对照基准](./cpp-asan-tsan-ubsan-overhead/) | [教程](https://geek-doc.cn/concepts/cpp-perf/cpp-asan-tsan-ubsan-overhead.html) | 日志/数据 |
| 综合实验 | [自动向量化对照基准（循环形态、restrict、对齐与展开干预）](./cpp-autovectorization-pragmas-alignment/) | [教程](https://geek-doc.cn/concepts/cpp-perf/cpp-autovectorization-pragmas-alignment.html) | 日志/数据 |
| 综合实验 | [异常、错误码与 Expected：三种错误传递机制的路径级成本基准](./cpp-exception-vs-error-code-cost/) | [教程](https://geek-doc.cn/concepts/cpp-perf/cpp-exception-vs-error-code-cost.html) | 日志/数据 |
| 综合实验 | [EDA 第三方头与项目宏冲突对照](./cpp-include-order-macro-collision-eda/) | [教程](https://geek-doc.cn/languages/cpp/intermediate/cpp-include-order-macro-collision-eda.html) | 日志/数据 |
| 综合实验 | [输入解析四路径吞吐基准（cpp-iostream-scanf-custom-parser）](./cpp-iostream-scanf-custom-parser/) | [教程](https://geek-doc.cn/concepts/cpp-perf/cpp-iostream-scanf-custom-parser.html) | 日志/数据 |
| 综合实验 | [四链接器全量/增量链接对照：ld.bfd / gold / lld / mold（cpp-linker-mold-lld-gold-benchmark）](./cpp-linker-mold-lld-gold-benchmark/) | [教程](https://geek-doc.cn/concepts/cpp-perf/cpp-linker-mold-lld-gold-benchmark.html) | 日志/数据 |
| 综合实验 | [C++ 链接时优化三档对照：无 LTO / 全量 LTO / ThinLTO（cpp-lto-thin-full-benchmark）](./cpp-lto-thin-full-benchmark/) | [教程](https://geek-doc.cn/concepts/cpp-perf/cpp-lto-thin-full-benchmark.html) | 日志/数据 |
| 综合实验 | [开寻址哈希表（线性探测）vs std::unordered_map 负载因子扫档](./cpp-open-addressing-hash-table/) | [教程](https://geek-doc.cn/concepts/cpp-perf/cpp-open-addressing-hash-table.html) | 日志/数据 |
| 综合实验 | [C++ 剖面引导优化两阶段基准：baseline / 插桩训练 / PGO 重建（cpp-pgo-two-stage-benchmark）](./cpp-pgo-two-stage-benchmark/) | [教程](https://geek-doc.cn/concepts/cpp-perf/cpp-pgo-two-stage-benchmark.html) | 日志/数据 |
| 综合实验 | [placement new 固定块对象池基准](./cpp-placement-new-object-pool/) | [教程](https://geek-doc.cn/concepts/cpp-perf/cpp-placement-new-object-pool.html) | 日志/数据 |
| 综合实验 | [RVO/NRVO、移动语义与 noexcept：vector 扩容为什么有时偷偷拷贝](./cpp-rvo-nrvo-move-noexcept/) | [教程](https://geek-doc.cn/concepts/cpp-perf/cpp-rvo-nrvo-move-noexcept.html) | 日志/数据 |
| 综合实验 | [shared_ptr 原子引用计数争用：线程扫档实测](./cpp-shared-ptr-refcount-contention/) | [教程](https://geek-doc.cn/concepts/cpp-perf/cpp-shared-ptr-refcount-contention.html) | 日志/数据 |
| 综合实验 | [自旋锁、互斥锁与自适应锁的临界区长度扫档基准](./cpp-spin-mutex-futex-critical-section/) | [教程](https://geek-doc.cn/concepts/cpp-perf/cpp-spin-mutex-futex-critical-section.html) | 日志/数据 |
| 综合实验 | [C++ 分离调试信息实测：strip 后还能不能用 gdb 还原崩溃栈](./cpp-split-debug-info-simulator-size/) | [教程](https://geek-doc.cn/concepts/cpp-perf/cpp-split-debug-info-simulator-size.html) | 日志/数据 |
| 综合实验 | [std::function 小对象缓冲阈值实测](./cpp-std-function-heap-alloc-threshold/) | [教程](https://geek-doc.cn/concepts/cpp-perf/cpp-std-function-heap-alloc-threshold.html) | 日志/数据 |
| 综合实验 | [std::string SSO、移动成本与 string_view 去拷贝边界实测](./cpp-string-sso-move-string-view/) | [教程](https://geek-doc.cn/concepts/cpp-perf/cpp-string-sso-move-string-view.html) | 日志/数据 |
| 综合实验 | [map / unordered_map / 排序 vector 查找性能对照基准](./cpp-unordered-map-sorted-vector-lookup/) | [教程](https://geek-doc.cn/concepts/cpp-perf/cpp-unordered-map-sorted-vector-lookup.html) | 日志/数据 |
| 综合实验 | [cpp-variant-vs-virtual-dispatch](./cpp-variant-vs-virtual-dispatch/) | [教程](https://geek-doc.cn/concepts/cpp-perf/cpp-variant-vs-virtual-dispatch.html) | 日志/数据 |
| 综合实验 | [vector / deque / list 遍历与插删成本基准](./cpp-vector-deque-list-traversal/) | [教程](https://geek-doc.cn/concepts/cpp-perf/cpp-vector-deque-list-traversal.html) | 日志/数据 |
| 综合实验 | [虚函数去虚化条件基准：五种调用形态 × none/LTO/PGO 三档（cpp-virtual-devirtualization-conditions）](./cpp-virtual-devirtualization-conditions/) | [教程](https://geek-doc.cn/concepts/cpp-perf/cpp-virtual-devirtualization-conditions.html) | 日志/数据 |
| 综合实验 | [digital-ic-p01-logic-lab](./digital-ic-p01-logic-lab/) | [教程](https://geek-doc.cn/chip-design/beginner/seed-why-binary-zero-one.html) | 见 README |
| 综合实验 | [always_comb 敏感列表与函数引用实验](./dv-always-comb-sensitivity-function/) | [教程](https://geek-doc.cn/chip-design/verification/dv-always-comb-sensitivity-function.html) | 日志/数据 |
| 综合实验 | [SystemVerilog 数组综合支持矩阵实验](./dv-array-synthesis-support-matrix/) | [教程](https://geek-doc.cn/chip-design/verification/dv-array-synthesis-support-matrix.html) | 日志/数据 |
| 综合实验 | [异步复位释放窗口定向实验](./dv-async-reset-release-window/) | [教程](https://geek-doc.cn/chip-design/verification/dv-async-reset-release-window.html) | 日志/数据 |
| 综合实验 | [级联计数器终端使能边界实验](./dv-cascade-counter-terminal-enable/) | [教程](https://geek-doc.cn/chip-design/verification/dv-cascade-counter-terminal-enable.html) | 见 README |
| 综合实验 | [case / casez / casex 四态选择实验](./dv-casez-casex-x-propagation-test/) | [教程](https://geek-doc.cn/chip-design/verification/dv-casez-casex-x-propagation-test.html) | 日志/数据 |
| 综合实验 | [时钟使能与门控的逐节点翻转实验](./dv-clock-enable-vs-gating-activity/) | [教程](https://geek-doc.cn/chip-design/verification/dv-clock-enable-vs-gating-activity.html) | 日志/数据 |
| 综合实验 | [组合逻辑默认赋值与分支覆盖实验](./dv-comb-default-assignment-mutation/) | [教程](https://geek-doc.cn/chip-design/verification/dv-comb-default-assignment-mutation.html) | 日志/数据 |
| 综合实验 | [组合环路零延时仿真检测实验](./dv-comb-loop-zero-delay-detection/) | [教程](https://geek-doc.cn/chip-design/verification/dv-comb-loop-zero-delay-detection.html) | 日志/数据 |
| 综合实验 | [D 锁存器透明窗时间戳自检](./dv-d-latch-transparent-window-test/) | [教程](https://geek-doc.cn/chip-design/verification/dv-d-latch-transparent-window-test.html) | 日志/数据 + 图/波形 |
| 综合实验 | [dv-delay-rtl-tb-dual-use](./dv-delay-rtl-tb-dual-use/) | 待补链接 | 见 README |
| 综合实验 | [D触发器采样竞争：驱动时刻隔离实验](./dv-dff-sampling-race-isolation/) | [教程](https://geek-doc.cn/chip-design/verification/dv-dff-sampling-race-isolation.html) | 日志/数据 + 图/波形 |
| 综合实验 | [分频时钟改时钟使能的事务等价实验](./dv-divided-clock-to-enable-refactor/) | [教程](https://geek-doc.cn/chip-design/verification/dv-divided-clock-to-enable-refactor.html) | 日志/数据 + 图/波形 |
| 综合实验 | [enum 状态非法转换与恢复检查](./dv-enum-state-illegal-cast/) | [教程](https://geek-doc.cn/chip-design/verification/dv-enum-state-illegal-cast.html) | 日志/数据 |
| 综合实验 | [FSM 场景覆盖空洞：双失败后恢复](./dv-fsm-coverage-scenario-hole/) | [教程](https://geek-doc.cn/chip-design/verification/dv-fsm-coverage-scenario-hole.html) | 日志/数据 |
| 综合实验 | [FSM 状态编码恢复实验](./dv-fsm-encoding-reset-recovery/) | [教程](https://geek-doc.cn/chip-design/verification/dv-fsm-encoding-reset-recovery.html) | 日志/数据 + 图/波形 |
| 综合实验 | [FSM 状态编码的加权翻转统计](./dv-fsm-encoding-toggle-workload/) | [教程](https://geek-doc.cn/chip-design/verification/dv-fsm-encoding-toggle-workload.html) | 日志/数据 |
| 综合实验 | [FSM 非法状态测试矩阵](./dv-fsm-illegal-state-matrix/) | [教程](https://geek-doc.cn/chip-design/verification/dv-fsm-illegal-state-matrix.html) | 日志/数据 |
| 综合实验 | [FSM寄存输出的延迟契约实验](./dv-fsm-registered-output-latency-contract/) | [教程](https://geek-doc.cn/chip-design/verification/dv-fsm-registered-output-latency-contract.html) | 日志/数据 |
| 综合实验 | [FSM 规格到回归的可机检追踪](./dv-fsm-spec-to-regression-trace/) | [教程](https://geek-doc.cn/chip-design/verification/dv-fsm-spec-to-regression-trace.html) | 日志/数据 |
| 综合实验 | [FSM 三种过程写法输出等价对照](./dv-fsm-style-output-equivalence/) | [教程](https://geek-doc.cn/chip-design/verification/dv-fsm-style-output-equivalence.html) | 日志/数据 |
| 综合实验 | [full_case / parallel_case 仿真与综合差异实验](./dv-full-parallel-case-simulation-mismatch/) | [教程](https://geek-doc.cn/chip-design/verification/dv-full-parallel-case-simulation-mismatch.html) | 日志/数据 |
| 综合实验 | [function 与 task 的可综合边界实验](./dv-function-task-synthesis-subset/) | [教程](https://geek-doc.cn/chip-design/verification/dv-function-task-synthesis-subset.html) | 日志/数据 |
| 综合实验 | [generate for 索引连接与错位故障实验](./dv-generate-for-index-connection/) | [教程](https://geek-doc.cn/chip-design/verification/dv-generate-for-index-connection.html) | 日志/数据 |
| 综合实验 | [generate if 与 ifdef 的 2×2 配置实验](./dv-generate-if-ifdef-config-matrix/) | [教程](https://geek-doc.cn/chip-design/verification/dv-generate-if-ifdef-config-matrix.html) | 日志/数据 |
| 综合实验 | [无毛刺门控时钟的 enable 相位与脉冲宽度实验](./dv-glitch-free-clock-gate-enable-test/) | [教程](https://geek-doc.cn/chip-design/verification/dv-glitch-free-clock-gate-enable-test.html) | 日志/数据 + 图/波形 |
| 综合实验 | [层次状态机进出动作的一次性检查](./dv-hierarchical-fsm-enter-exit-actions/) | [教程](https://geek-doc.cn/chip-design/verification/dv-hierarchical-fsm-enter-exit-actions.html) | 日志/数据 |
| 综合实验 | [保持时间沿后定向扫参](./dv-hold-window-directed-vectors/) | [教程](https://geek-doc.cn/chip-design/verification/dv-hold-window-directed-vectors.html) | 日志/数据 |
| 综合实验 | [if/case 优先级与功能等价实验](./dv-if-case-priority-equivalence/) | [教程](https://geek-doc.cn/chip-design/verification/dv-if-case-priority-equivalence.html) | 日志/数据 |
| 综合实验 | [SystemVerilog initial 初值与同步复位对照实验](./dv-initial-value-simulation-synthesis-gap/) | [教程](https://geek-doc.cn/chip-design/verification/dv-initial-value-simulation-synthesis-gap.html) | 日志/数据 |
| 综合实验 | [interface modport 方向契约](./dv-interface-modport-direction-contract/) | [教程](https://geek-doc.cn/chip-design/verification/dv-interface-modport-direction-contract.html) | 见 README |
| 综合实验 | [JK 到 D 的激励转换等价实验](./dv-jk-to-d-excitation-equivalence/) | [教程](https://geek-doc.cn/chip-design/verification/dv-jk-to-d-excitation-equivalence.html) | 日志/数据 |
| 综合实验 | [锁存器使能毛刺与窄脉冲过滤实验](./dv-latch-enable-glitch-audit/) | [教程](https://geek-doc.cn/chip-design/verification/dv-latch-enable-glitch-audit.html) | 日志/数据 + 图/波形 |
| 综合实验 | [锁存器与触发器综合识别变异实验](./dv-latch-ff-synthesis-mutation/) | [教程](https://geek-doc.cn/chip-design/verification/dv-latch-ff-synthesis-mutation.html) | 日志/数据 |
| 综合实验 | [4 位 LFSR 多项式变异与全初态吸引环验证](./dv-lfsr-polynomial-mutation-test/) | [教程](https://geek-doc.cn/chip-design/verification/dv-lfsr-polynomial-mutation-test.html) | 日志/数据 |
| 综合实验 | [4 位 LFSR 的周期、状态集合与首次重复自检](./dv-lfsr-stimulus-period-oracle/) | [教程](https://geek-doc.cn/chip-design/verification/dv-lfsr-stimulus-period-oracle.html) | 日志/数据 |
| 综合实验 | [SystemVerilog logic 单驱动规则实验](./dv-logic-single-driver-rule/) | [教程](https://geek-doc.cn/chip-design/verification/dv-logic-single-driver-rule.html) | 日志/数据 + 图/波形 |
| 综合实验 | [dv-macro-parameter-scope-collision](./dv-macro-parameter-scope-collision/) | 待补链接 | 见 README |
| 综合实验 | [主从触发器边沿隔离实验](./dv-master-slave-edge-isolation/) | [教程](https://geek-doc.cn/chip-design/verification/dv-master-slave-edge-isolation.html) | 日志/数据 + 图/波形 |
| 综合实验 | [module 端口位宽连接审计](./dv-module-port-width-connection-audit/) | [教程](https://geek-doc.cn/chip-design/verification/dv-module-port-width-connection-audit.html) | 日志/数据 |
| 综合实验 | [Moore 与 Mealy 输出事件对照实验](./dv-moore-mealy-output-glitch-test/) | [教程](https://geek-doc.cn/chip-design/verification/dv-moore-mealy-output-glitch-test.html) | 日志/数据 |
| 综合实验 | [多比特总线逐位同步定向实验](./dv-multibus-independent-sync-mutation/) | [教程](https://geek-doc.cn/chip-design/verification/dv-multibus-independent-sync-mutation.html) | 日志/数据 |
| 综合实验 | [多驱动 X 定位实验](./dv-multidriver-x-resolution-debug/) | [教程](https://geek-doc.cn/chip-design/verification/dv-multidriver-x-resolution-debug.html) | 日志/数据 |
| 综合实验 | [命名端口连接回归](./dv-named-port-reorder-regression/) | [教程](https://geek-doc.cn/chip-design/verification/dv-named-port-reorder-regression.html) | 日志/数据 |
| 综合实验 | [非阻塞赋值 RHS 快照与 scoreboard 采样点](./dv-nba-rhs-snapshot-scoreboard/) | [教程](https://geek-doc.cn/chip-design/verification/dv-nba-rhs-snapshot-scoreboard.html) | 日志/数据 |
| 综合实验 | [嵌套三目优先级实验](./dv-nested-ternary-priority-mux/) | [教程](https://geek-doc.cn/chip-design/verification/dv-nested-ternary-priority-mux.html) | 日志/数据 |
| 综合实验 | [模10计数器同拍优先级自检](./dv-non-power-counter-reload-race/) | [教程](https://geek-doc.cn/chip-design/verification/dv-non-power-counter-reload-race.html) | 日志/数据 |
| 综合实验 | [独热 FSM 综合不变量实验](./dv-onehot-fsm-synthesis-invariants/) | [教程](https://geek-doc.cn/chip-design/verification/dv-onehot-fsm-synthesis-invariants.html) | 日志/数据 + 图/波形 |
| 综合实验 | [1101101 重叠序列检测回退实验](./dv-overlap-detector-backtrack-cases/) | [教程](https://geek-doc.cn/chip-design/verification/dv-overlap-detector-backtrack-cases.html) | 日志/数据 |
| 综合实验 | [packed struct 位布局检查](./dv-packed-struct-bit-layout-check/) | [教程](https://geek-doc.cn/chip-design/verification/dv-packed-struct-bit-layout-check.html) | 日志/数据 |
| 综合实验 | [parameter 位宽、深度与地址宽合法域实验](./dv-parameter-width-illegal-config/) | [教程](https://geek-doc.cn/chip-design/verification/dv-parameter-width-illegal-config.html) | 日志/数据 |
| 综合实验 | [PISO 装载与移位冲突验证](./dv-piso-load-shift-collision/) | [教程](https://geek-doc.cn/chip-design/verification/dv-piso-load-shift-collision.html) | 日志/数据 |
| 综合实验 | [PWM 占空比周期中更新与影子寄存器实验](./dv-pwm-duty-update-boundary/) | [教程](https://geek-doc.cn/chip-design/verification/dv-pwm-duty-update-boundary.html) | 日志/数据 + 图/波形 |
| 综合实验 | [寄存器堆同址读写契约定向实验](./dv-regfile-write-read-collision/) | [教程](https://geek-doc.cn/chip-design/verification/dv-regfile-write-read-collision.html) | 日志/数据 |
| 综合实验 | [部分寄存器复位审查实验](./dv-reset-partial-register-state-audit/) | [教程](https://geek-doc.cn/chip-design/verification/dv-reset-partial-register-state-audit.html) | 日志/数据 |
| 综合实验 | [复位同步器结构检查定向实验](./dv-reset-synchronizer-reset-tree-check/) | [教程](https://geek-doc.cn/chip-design/verification/dv-reset-synchronizer-reset-tree-check.html) | 日志/数据 |
| 综合实验 | [环形指针回绕不变量实验](./dv-ring-pointer-wrap-invariants/) | [教程](https://geek-doc.cn/chip-design/verification/dv-ring-pointer-wrap-invariants.html) | 日志/数据 |
| 综合实验 | [安全 FSM 看门狗活性定向验证](./dv-safe-fsm-watchdog-liveness/) | [教程](https://geek-doc.cn/chip-design/verification/dv-safe-fsm-watchdog-liveness.html) | 日志/数据 |
| 综合实验 | [1101序列检测器：独立字符串后缀参考模型](./dv-sequence-detector-prefix-oracle/) | [教程](https://geek-doc.cn/chip-design/verification/dv-sequence-detector-prefix-oracle.html) | 日志/数据 |
| 综合实验 | [时序块阻塞赋值顺序与同沿采样实验](./dv-sequential-blocking-race-mutation/) | [教程](https://geek-doc.cn/chip-design/verification/dv-sequential-blocking-race-mutation.html) | 见 README |
| 综合实验 | [建立时间定向测试：沿前扫参实验](./dv-setup-window-directed-vectors/) | [教程](https://geek-doc.cn/chip-design/verification/dv-setup-window-directed-vectors.html) | 日志/数据 |
| 综合实验 | [移位延时线拍数：使能、旁路与复位下的事务年龄](./dv-shift-delay-enable-latency/) | [教程](https://geek-doc.cn/chip-design/verification/dv-shift-delay-enable-latency.html) | 日志/数据 |
| 综合实验 | [移位寄存器边界自检实验](./dv-shift-register-boundary-self-check/) | [教程](https://geek-doc.cn/chip-design/verification/dv-shift-register-boundary-self-check.html) | 日志/数据 |
| 综合实验 | [SystemVerilog 符号位宽表达式矩阵](./dv-signed-width-expression-matrix/) | [教程](https://geek-doc.cn/chip-design/verification/dv-signed-width-expression-matrix.html) | 日志/数据 |
| 综合实验 | [SIPO 帧对齐恢复验证](./dv-sipo-frame-alignment-recovery/) | [教程](https://geek-doc.cn/chip-design/verification/dv-sipo-frame-alignment-recovery.html) | 日志/数据 |
| 综合实验 | [双寄存器实验：分离固定时钟偏差与确定性周期抖动](./dv-skew-jitter-testbench-separation/) | [教程](https://geek-doc.cn/chip-design/verification/dv-skew-jitter-testbench-separation.html) | 日志/数据 |
| 综合实验 | [SR 锁存器非法输入恢复实验](./dv-sr-latch-illegal-recovery/) | [教程](https://geek-doc.cn/chip-design/verification/dv-sr-latch-illegal-recovery.html) | 日志/数据 + 图/波形 |
| 综合实验 | [SR 锁存器状态保持自检与故障注入](./dv-sr-latch-state-hold-check/) | [教程](https://geek-doc.cn/chip-design/verification/dv-sr-latch-state-hold-check.html) | 日志/数据 + 图/波形 |
| 综合实验 | [同步与异步复位的断言和释放对照实验](./dv-sync-async-reset-assertion-semantics/) | [教程](https://geek-doc.cn/chip-design/verification/dv-sync-async-reset-assertion-semantics.html) | 日志/数据 |
| 综合实验 | [同步器级间组合逻辑变异实验](./dv-synchronizer-comb-logic-mutation/) | [教程](https://geek-doc.cn/chip-design/verification/dv-synchronizer-comb-logic-mutation.html) | 日志/数据 |
| 综合实验 | [可综合语句正向测试实验](./dv-synthesizable-subset-positive-tests/) | [教程](https://geek-doc.cn/chip-design/verification/dv-synthesizable-subset-positive-tests.html) | 日志/数据 |
| 综合实验 | [T 触发器分频占空比与使能毛刺实验](./dv-tff-divider-enable-duty/) | [教程](https://geek-doc.cn/chip-design/verification/dv-tff-divider-enable-duty.html) | 日志/数据 |
| 综合实验 | [时序违例下的三种解析模型与 X 乐观](./dv-timing-violation-x-optimism/) | [教程](https://geek-doc.cn/chip-design/verification/dv-timing-violation-x-optimism.html) | 日志/数据 + 图/波形 |
| 综合实验 | [两级同步器解析时间教学实验](./dv-two-flop-synchronizer-resolution-time/) | [教程](https://geek-doc.cn/chip-design/verification/dv-two-flop-synchronizer-resolution-time.html) | 日志/数据 |
| 综合实验 | [加减计数器换向契约实验](./dv-updown-counter-direction-switch/) | [教程](https://geek-doc.cn/chip-design/verification/dv-updown-counter-direction-switch.html) | 日志/数据 |
| 综合实验 | [自动售货机找零与出货原子事务验证](./dv-vending-change-atomic-output/) | [教程](https://geek-doc.cn/chip-design/verification/dv-vending-change-atomic-output.html) | 日志/数据 |
| 综合实验 | [Verilog wire/reg 赋值变异矩阵](./dv-wire-reg-procedural-assignment-mutations/) | [教程](https://geek-doc.cn/chip-design/verification/dv-wire-reg-procedural-assignment-mutations.html) | 日志/数据 |
| 综合实验 | [开源 EDA 工具报错复现实验](./eda-errlog-batch1/) | [教程](https://geek-doc.cn/eda/ts-yosys-error-no-top-module.html) | 日志/数据 + 图/波形 |
| 综合实验 | [FST 与 VCD 波形实测：同一份 RTL 的运行耗时、内存与落盘体积对照](./fst-vcd-trace-runtime-storage/) | [教程](https://geek-doc.cn/tools/disk/fst-vcd-trace-runtime-storage.html) | 日志/数据 |
| 综合实验 | [门级网表仿真（GLS）：RTL 与网表逐行比对（gls-netlist-simulation-iverilog）](./gls-netlist-simulation-iverilog/) | [教程](https://geek-doc.cn/chip-design/intermediate/gls-netlist-simulation-iverilog.html) | output/ |
| 综合实验 | [iverilog 参数绑定失败报错复现：defparam 指向不存在的参数/层级](./iverilog-cannot-bind-param/) | [教程](https://geek-doc.cn/eda/ts-iverilog-cannot-bind-param.html) | 见 README |
| 综合实验 | [iverilog 模块重复定义报错复现实验](./iverilog-duplicate-module/) | [教程](https://geek-doc.cn/eda/ts-iverilog-duplicate-module.html) | 见 README |
| 综合实验 | [iverilog inout 端口连接错误复现](./iverilog-inout-connect/) | [教程](https://geek-doc.cn/eda/ts-iverilog-inout-connect.html) | 日志/数据 |
| 综合实验 | [iverilog-numeric-truncation](./iverilog-numeric-truncation/) | [教程](https://geek-doc.cn/eda/ts-iverilog-numeric-truncation.html) | 见 README |
| 综合实验 | [iverilog 位选越界（part-select out of bound）复现实验](./iverilog-part-select-oob/) | [教程](https://geek-doc.cn/eda/ts-iverilog-part-select-oob.html) | 见 README |
| 综合实验 | [iverilog 端口位宽不匹配警告复现实验](./iverilog-port-width-mismatch/) | [教程](https://geek-doc.cn/eda/ts-iverilog-port-width-mismatch.html) | 日志/数据 |
| 综合实验 | [iverilog-sensitivity-list](./iverilog-sensitivity-list/) | [教程](https://geek-doc.cn/eda/ts-iverilog-sensitivity-list.html) | 见 README |
| 综合实验 | [iverilog timescale 继承警告复现](./iverilog-timescale-inherit/) | [教程](https://geek-doc.cn/eda/ts-iverilog-timescale-inherit.html) | 日志/数据 |
| 综合实验 | [iverilog 宏未定义报错（macro undefined）复现与修复](./iverilog-undefined-macro/) | [教程](https://geek-doc.cn/eda/ts-iverilog-undefined-macro.html) | 日志/数据 |
| 综合实验 | [iverilog 仿真跑完无波形输出（$dumpfile/$dumpvars 缺漏排查）](./iverilog-vcd-dumpvars-missing/) | [教程](https://geek-doc.cn/eda/ts-iverilog-vcd-dumpvars-missing.html) | 见 README |
| 综合实验 | [Icarus Verilog 与 Verilator 双仿真器最小对照（iverilog-verilator-first-lesson）](./iverilog-verilator-first-lesson/) | [教程](https://geek-doc.cn/eda/onboarding/iverilog-first-lesson.html) | 见 README |
| 综合实验 | [klayout-drc-script-macro-error](./klayout-drc-script-macro-error/) | [教程](https://geek-doc.cn/eda/ts-klayout-drc-script-macro-error.html) | 见 README |
| 综合实验 | [klayout-gds-read-fail](./klayout-gds-read-fail/) | [教程](https://geek-doc.cn/eda/ts-klayout-gds-read-fail.html) | 见 README |
| 综合实验 | [kvm-not-available-errors：KVM 不可用的三类报错与 TCG 兜底](./kvm-not-available-errors/) | [教程](https://geek-doc.cn/soc-qemu/kvm-not-available-errors.html) | 日志/数据 |
| 综合实验 | [LDO 关断反向电流与主动放电教学仿真](./ldo-reverse-current-shutdown-discharge/) | [教程](https://geek-doc.cn/chip-design/intermediate/ldo-reverse-current-shutdown-discharge.html) | 日志/数据 |
| 综合实验 | [Yosys 逻辑等价检查（LEC）：RTL vs 综合网表（lec-yosys-equiv-opt）](./lec-yosys-equiv-opt/) | [教程](https://geek-doc.cn/chip-design/intermediate/lec-yosys-equiv-opt.html) | output/ |
| 综合实验 | [fio 扫档：块设备队列深度 iodepth 怎样换吞吐与延迟](./linux-blk-mq-iodepth-scaling/) | [教程](https://geek-doc.cn/concepts/storage/linux-blk-mq-iodepth-scaling.html) | 日志/数据 |
| 综合实验 | [bpftrace 剖析 malloc 调用点：定位内存增长源头](./linux-bpftrace-malloc-stack-profiling/) | [教程](https://geek-doc.cn/concepts/perf/linux-bpftrace-malloc-stack-profiling.html) | 日志/数据 |
| 综合实验 | [CFS nice 权重与 CPU 时间占比对照基准](./linux-cfs-nice-weight-throughput/) | [教程](https://geek-doc.cn/concepts/process/linux-cfs-nice-weight-throughput.html) | 日志/数据 |
| 综合实验 | [cgroup v2 cpu.max 带宽限制与节流延迟对照基准](./linux-cgroup-v2-cpu-max-throttling/) | [教程](https://geek-doc.cn/concepts/container/linux-cgroup-v2-cpu-max-throttling.html) | 日志/数据 |
| 综合实验 | [cgroup v2 memory.high / memory.max 回收、PSI 与 OOM 对照实验](./linux-cgroup-v2-memory-max-reclaim-psi/) | [教程](https://geek-doc.cn/concepts/container/linux-cgroup-v2-memory-max-reclaim-psi.html) | 日志/数据 |
| 综合实验 | [CPU 隔离实测：isolcpus 能把尾延迟压下去多少](./linux-cpu-isolation-isolcpus-nohz/) | [教程](https://geek-doc.cn/concepts/process/linux-cpu-isolation-isolcpus-nohz.html) | 日志/数据 |
| 综合实验 | [脏页回写阈值调参：vm.dirty_ratio 与 dirty_background_ratio 的实测取舍](./linux-dirty-writeback-tuning/) | [教程](https://geek-doc.cn/concepts/storage/linux-dirty-writeback-tuning.html) | 日志/数据 |
| 综合实验 | [ext4 与 xfs 元数据性能对照：2 万小文件的创建、遍历与删除实测](./linux-filesystem-ext4-xfs-meta/) | [教程](https://geek-doc.cn/concepts/storage/linux-filesystem-ext4-xfs-meta.html) | 日志/数据 |
| 综合实验 | [ptmalloc、jemalloc、tcmalloc 多线程争用实测](./linux-malloc-ptmalloc-jemalloc-tcmalloc/) | [教程](https://geek-doc.cn/concepts/process/linux-malloc-ptmalloc-jemalloc-tcmalloc.html) | 日志/数据 |
| 综合实验 | [STREAM 风格内存带宽基准（Copy / Scale / Add / Triad）](./linux-memory-bandwidth-stream-bench/) | [教程](https://geek-doc.cn/concepts/memory/linux-memory-bandwidth-stream-bench.html) | 日志/数据 |
| 综合实验 | [页缓存命中率怎样实测：mincore + fio 的冷热读对照实验](./linux-page-cache-hit-ratio-measure/) | [教程](https://geek-doc.cn/concepts/storage/linux-page-cache-hit-ratio-measure.html) | 日志/数据 |
| 综合实验 | [minor/major 缺页单次成本对照基准](./linux-page-fault-minor-major-cost/) | [教程](https://geek-doc.cn/concepts/process/linux-page-fault-minor-major-cost.html) | 日志/数据 |
| 综合实验 | [单队列网卡软中断分流实测：RSS / RPS / RFS 四组对照](./linux-rps-rfs-xps-softirq/) | [教程](https://geek-doc.cn/concepts/network/linux-rps-rfs-xps-softirq.html) | 日志/数据 |
| 综合实验 | [systemd 单元资源指令到 cgroup v2 接口的对照实验](./linux-systemd-unit-resource-limits/) | [教程](https://geek-doc.cn/concepts/container/linux-systemd-unit-resource-limits.html) | 日志/数据 |
| 综合实验 | [短连接建连成本：TIME_WAIT 与临时端口压力实测](./linux-tcp-connect-cost-timewait/) | [教程](https://geek-doc.cn/concepts/network/linux-tcp-connect-cost-timewait.html) | 日志/数据 |
| 综合实验 | [THP 三策略（never / madvise / always）收益与代价对照基准](./linux-thp-madvise-always-benefit/) | [教程](https://geek-doc.cn/concepts/memory/linux-thp-madvise-always-benefit.html) | 日志/数据 |
| 综合实验 | [zswap 开/关 × 可压缩/不可压缩负载的四格对照实验](./linux-zswap-vs-swap-pressure/) | [教程](https://geek-doc.cn/concepts/memory/linux-zswap-vs-swap-pressure.html) | 日志/数据 |
| 综合实验 | [Netgen LVS setup 配置错误复现](./netgen-lvs-setup-config-error/) | [教程](https://geek-doc.cn/eda/netgen-lvs-setup-config-error.html) | 日志/数据 |
| 综合实验 | [OpenCode 接入国产模型并完成一次真实改码任务](./opencode-getting-started/) | [教程](https://geek-doc.cn/ai-tools/agent-compare/opencode-getting-started-cn.html) | 日志/数据 |
| 综合实验 | [openlane-antenna-violation：OpenLANE 天线违例复现与修复策略对照](./openlane-antenna-violation/) | [教程](https://geek-doc.cn/eda/ts-openlane-antenna-violation.html) | 日志/数据 |
| 综合实验 | [openlane-config-key-unknown](./openlane-config-key-unknown/) | [教程](https://geek-doc.cn/eda/ts-openlane-config-key-unknown.html) | 日志/数据 |
| 综合实验 | [openlane-fastroute-congestion：OpenLANE FastRoute 布线拥塞复现](./openlane-fastroute-congestion/) | [教程](https://geek-doc.cn/eda/ts-openlane-fastroute-congestion-fail.html) | 日志/数据 |
| 综合实验 | [openlane-magic-drc-errors：Magic 独立 DRC 间距违例复现](./openlane-magic-drc-errors/) | [教程](https://geek-doc.cn/eda/ts-openlane-magic-drc-errors.html) | 日志/数据 |
| 综合实验 | [openlane-pdk-version-mismatch](./openlane-pdk-version-mismatch/) | [教程](https://geek-doc.cn/eda/ts-openlane-pdk-version-mismatch.html) | 日志/数据 |
| 综合实验 | [openlane-pdn-pitch-error：OpenLANE PDN pitch 不对齐制造网格复现](./openlane-pdn-pitch-error/) | [教程](https://geek-doc.cn/eda/ts-openlane-pdn-pitch-error.html) | 日志/数据 |
| 综合实验 | [openlane-pl-target-density](./openlane-pl-target-density/) | [教程](https://geek-doc.cn/eda/ts-openlane-pl-target-density.html) | 日志/数据 |
| 综合实验 | [openlane-resume-from-tag](./openlane-resume-from-tag/) | [教程](https://geek-doc.cn/eda/ts-openlane-resume-from-tag.html) | 日志/数据 |
| 综合实验 | [openlane-wsl-path-issue：Docker bind mount 盘符路径报错复现](./openlane-wsl-path-issue/) | [教程](https://geek-doc.cn/eda/ts-openlane-wsl-path-issue.html) | 日志/数据 |
| 综合实验 | [param-fsm-binary-onehot](./param-fsm-binary-onehot/) | [教程](https://geek-doc.cn/chip-design/beginner/param-fsm-binary-onehot.html) | 见 README |
| 综合实验 | [qcow2 镜像打不开的三类故障复现](./qcow2-image-open-errors/) | [教程](https://geek-doc.cn/soc-qemu/qcow2-image-open-errors.html) | 见 README |
| 综合实验 | [qemu-command-line-annotated：一条完整 QEMU 启动命令的逐参数实验](./qemu-command-line-annotated/) | [教程](https://geek-doc.cn/soc-qemu/qemu-command-line-annotated.html) | 见 README |
| 综合实验 | [qemu-direct-kernel-initramfs：跳过引导加载器直接引导 RISC-V 内核](./qemu-direct-kernel-initramfs/) | [教程](https://geek-doc.cn/soc-qemu/qemu-direct-kernel-initramfs.html) | 日志/数据 |
| 综合实验 | [qemu-firmware-single-step：从复位到 U-Boot 的地址级调试](./qemu-firmware-single-step/) | [教程](https://geek-doc.cn/soc-qemu/qemu-firmware-single-step.html) | 见 README |
| 综合实验 | [qemu-gdb-multiarch-setup：跨架构 gdb 环境与 QEMU gdbstub 连接实验](./qemu-gdb-multiarch-setup/) | [教程](https://geek-doc.cn/soc-qemu/qemu-gdb-multiarch-setup.html) | 见 README |
| 综合实验 | [qemu-gdb-trap-entry：受控观察 RISC-V ecall 与 mret](./qemu-gdb-trap-entry/) | [教程](https://geek-doc.cn/soc-qemu/qemu-gdb-trap-entry.html) | 见 README |
| 综合实验 | [qemu-gdbstub-basics：QEMU gdbstub 握手与第一个断点实验](./qemu-gdbstub-basics/) | [教程](https://geek-doc.cn/soc-qemu/qemu-gdbstub-how-it-works.html) | 见 README |
| 综合实验 | [qemu-gdbstub-connect-errors](./qemu-gdbstub-connect-errors/) | [教程](https://geek-doc.cn/soc-qemu/qemu-gdbstub-connect-errors.html) | 日志/数据 |
| 综合实验 | [qemu-install-linux-distro：两大包管理体系下装齐 QEMU](./qemu-install-linux-distro/) | [教程](https://geek-doc.cn/soc-qemu/qemu-install-linux-distro.html) | 日志/数据 |
| 综合实验 | [QEMU -kernel/-bios 加载失败四类报错复现](./qemu-kernel-not-found-error/) | [教程](https://geek-doc.cn/soc-qemu/qemu-kernel-not-found-error.html) | 见 README |
| 综合实验 | [qemu-monitor-basics：QEMU monitor 运行时观测与快照实验](./qemu-monitor-basics/) | [教程](https://geek-doc.cn/soc-qemu/qemu-monitor-basics.html) | 见 README |
| 综合实验 | [qemu-no-serial-output](./qemu-no-serial-output/) | [教程](https://geek-doc.cn/soc-qemu/qemu-no-serial-output.html) | 日志/数据 |
| 综合实验 | [qemu-port-forwarding-hostfwd：SLIRP hostfwd 端口转发实验](./qemu-port-forwarding-hostfwd/) | [教程](https://geek-doc.cn/soc-qemu/qemu-port-forwarding-hostfwd.html) | 见 README |
| 综合实验 | [qemu-qcow2-basics：qcow2 镜像管理五组真机实验](./qemu-qcow2-basics/) | [教程](https://geek-doc.cn/soc-qemu/qemu-img-create-info-convert.html) | 见 README |
| 综合实验 | [qemu-riscv-linux-distro：QEMU 启动完整 RISC-V Linux 发行版](./qemu-riscv-linux-distro/) | [教程](https://geek-doc.cn/soc-qemu/qemu-riscv-linux-distro.html) | 日志/数据 |
| 综合实验 | [qemu-riscv-virt-first-boot：零工具链跑通第一个 RISC-V 虚拟平台](./qemu-riscv-virt-first-boot/) | [教程](https://geek-doc.cn/soc-qemu/qemu-install-first-riscv-virt.html) | 见 README |
| 综合实验 | [qemu-serial-console-wiring：三种串口控制台接线对照实验](./qemu-serial-console-wiring/) | [教程](https://geek-doc.cn/soc-qemu/qemu-serial-console-wiring.html) | 见 README |
| 综合实验 | [qemu-slirp-network-checklist：SLIRP 用户网络连不上网的五检查点复现](./qemu-slirp-network-checklist/) | [教程](https://geek-doc.cn/soc-qemu/qemu-slirp-network-checklist.html) | 见 README |
| 综合实验 | [qemu-slirp-user-network：SLIRP 用户态网络默认行为实验](./qemu-slirp-user-network/) | [教程](https://geek-doc.cn/soc-qemu/qemu-slirp-user-network.html) | 见 README |
| 综合实验 | [qemu-system-vs-user-mode：整机模拟与单进程转译的实测对照](./qemu-system-vs-user-mode/) | [教程](https://geek-doc.cn/soc-qemu/qemu-system-vs-user-mode.html) | 日志/数据 |
| 综合实验 | [qemu-tap-bridge-network：tap 设备 + Linux bridge 二层联网](./qemu-tap-bridge-network/) | [教程](https://geek-doc.cn/soc-qemu/qemu-tap-bridge-network.html) | 日志/数据 |
| 综合实验 | [qemu-user-cross-arch-binary：x86 主机直接跑 RISC-V ELF](./qemu-user-cross-arch-binary/) | [教程](https://geek-doc.cn/soc-qemu/qemu-user-cross-arch-binary.html) | 日志/数据 |
| 综合实验 | [Quartus Lite 25.1 首个工程实战（led_blink）](./quartus-lite-first-project/) | [教程](https://geek-doc.cn/fpga/beginner/quartus-lite-first-project.html) | 日志/数据 + 图/波形 |
| 综合实验 | [quartus-multicycle-path](./quartus-multicycle-path/) | [教程](https://geek-doc.cn/fpga/intermediate/quartus-multicycle-path.html) | 日志/数据 |
| 综合实验 | [quartus-timequest-first-timing](./quartus-timequest-first-timing/) | [教程](https://geek-doc.cn/fpga/beginner/quartus-timequest-first-timing.html) | 日志/数据 |
| 综合实验 | [CMOS 反相器 VTC 与 Wp/Wn 扫描](./seed-inverter-vtc-sizing/) | [教程](https://geek-doc.cn/chip-design/beginner/seed-inverter-vtc-sizing.html) | 日志/数据 |
| 综合实验 | [4 位 ALU 的 iverilog 穷举自检查](./seed-iverilog-alu-self-check/) | [教程](https://geek-doc.cn/chip-design/beginner/seed-iverilog-alu-self-check.html) | 日志/数据 + 图/波形 |
| 综合实验 | [Python 真值表表达式验证](./seed-python-truth-table-check/) | [教程](https://geek-doc.cn/chip-design/beginner/seed-python-truth-table-check.html) | 见 README |
| 综合实验 | [sv-constraint-random-vs-cocotb](./sv-constraint-random-vs-cocotb/) | [教程](https://geek-doc.cn/chip-design/verification/sv-constraint-random-vs-cocotb.html) | output/ |
| 综合实验 | [Verilator CMake 增量编译的重编范围实验](./verilator-cmake-header-rebuild-scope/) | [教程](https://geek-doc.cn/concepts/cpp-perf/verilator-cmake-header-rebuild-scope.html) | 日志/数据 |
| 综合实验 | [Verilator 生成文件陈旧依赖实验（--MMD depfile 与 CMake/Ninja）](./verilator-generated-deps-stale-header/) | [教程](https://geek-doc.cn/eda/flow-verilator-generated-deps-stale-header.html) | 日志/数据 |
| 综合实验 | [verilator-lintoff-pragma：lint_off pragma 最小豁免实验](./verilator-lintoff-pragma/) | [教程](https://geek-doc.cn/eda/ts-verilator-lintoff-pragma.html) | 日志/数据 |
| 综合实验 | [Verilator 模型 C++ 优化等级（-O0/-O2/-O3）取舍实验](./verilator-opt-level-runtime-tradeoff/) | [教程](https://geek-doc.cn/eda/flow-verilator-opt-level-runtime-tradeoff.html) | 日志/数据 |
| 综合实验 | [Verilator output-split 分档与编译并行平衡实验](./verilator-output-split-compile-balance/) | [教程](https://geek-doc.cn/concepts/cpp-perf/verilator-output-split-compile-balance.html) | 日志/数据 |
| 综合实验 | [Verilator 多线程小设计实测：加速比倒挂、屏障成本与输出确定性](./verilator-threads-scaling-determinism/) | [教程](https://geek-doc.cn/eda/flow-verilator-threads-scaling-determinism.html) | 日志/数据 |
| 综合实验 | [Verilator 波形范围裁剪实测：全层次、接口层与关键状态的取舍](./verilator-trace-scope-filter-cost/) | [教程](https://geek-doc.cn/eda/flow-verilator-trace-scope-filter-cost.html) | 日志/数据 |
| 综合实验 | [verilator-warn-assigndly](./verilator-warn-assigndly/) | [教程](https://geek-doc.cn/eda/ts-verilator-warn-assigndly.html) | 见 README |
| 综合实验 | [Verilator BLKANDNBLK 复现实验](./verilator-warn-blkandnblk/) | [教程](https://geek-doc.cn/eda/ts-verilator-warn-blkandnblk.html) | 见 README |
| 综合实验 | [Verilator CASEOVERLAP 分支重叠复现实验](./verilator-warn-caseoverlap/) | [教程](https://geek-doc.cn/eda/ts-verilator-warn-caseoverlap.html) | 见 README |
| 综合实验 | [verilator-warn-casex 实验代码](./verilator-warn-casex/) | [教程](https://geek-doc.cn/eda/ts-verilator-warn-casex.html) | 见 README |
| 综合实验 | [verilator-warn-cmpconst](./verilator-warn-cmpconst/) | [教程](https://geek-doc.cn/eda/ts-verilator-warn-cmpconst.html) | 日志/数据 |
| 综合实验 | [verilator-warn-combdly](./verilator-warn-combdly/) | [教程](https://geek-doc.cn/eda/ts-verilator-warn-combdly.html) | 见 README |
| 综合实验 | [verilator-warn-declfilename](./verilator-warn-declfilename/) | [教程](https://geek-doc.cn/eda/ts-verilator-warn-declfilename.html) | 见 README |
| 综合实验 | [Verilator %Warning-IMPLICIT 隐式线网复现](./verilator-warn-implicit-wire/) | [教程](https://geek-doc.cn/eda/ts-verilator-warn-implicit-wire.html) | 日志/数据 |
| 综合实验 | [verilator-warn-initialdly](./verilator-warn-initialdly/) | [教程](https://geek-doc.cn/eda/ts-verilator-warn-initialdly.html) | 日志/数据 |
| 综合实验 | [verilator-warn-latch](./verilator-warn-latch/) | [教程](https://geek-doc.cn/eda/ts-verilator-warn-latch.html) | 日志/数据 |
| 综合实验 | [verilator-warn-pinmissing](./verilator-warn-pinmissing/) | [教程](https://geek-doc.cn/eda/ts-verilator-warn-pinmissing.html) | 日志/数据 |
| 综合实验 | [verilator-warn-pinnotfound](./verilator-warn-pinnotfound/) | [教程](https://geek-doc.cn/eda/ts-verilator-warn-pinnotfound.html) | 日志/数据 |
| 综合实验 | [verilator-warn-realcvt](./verilator-warn-realcvt/) | [教程](https://geek-doc.cn/eda/ts-verilator-warn-realcvt.html) | 见 README |
| 综合实验 | [verilator-warn-selrange](./verilator-warn-selrange/) | [教程](https://geek-doc.cn/eda/ts-verilator-warn-selrange.html) | 见 README |
| 综合实验 | [verilator-warn-syncasyncnet：SYNCASYNCNET 同步异步混用复现与修复](./verilator-warn-syncasyncnet/) | [教程](https://geek-doc.cn/eda/ts-verilator-warn-syncasyncnet.html) | 日志/数据 |
| 综合实验 | [verilator-warn-unusedparam](./verilator-warn-unusedparam/) | [教程](https://geek-doc.cn/eda/ts-verilator-warn-unusedparam.html) | 日志/数据 |
| 综合实验 | [Verilator VARHIDDEN 变量遮蔽警告复现实验](./verilator-warn-varhidden/) | [教程](https://geek-doc.cn/eda/ts-verilator-warn-varhidden.html) | 日志/数据 |
| 综合实验 | [Verilog RTL Starter Lab](./verilog-rtl-starter-lab/) | [教程](https://geek-doc.cn/chip-design/beginner/seed-verilog-rtl-starter-lab.html) | 见 README |
| 综合实验 | [yosys-check-combo-loop](./yosys-check-combo-loop/) | [教程](https://geek-doc.cn/eda/ts-yosys-check-combo-loop.html) | 见 README |
| 综合实验 | [Yosys 手工 pass 链与 synth 宏对照实验](./yosys-custom-pass-chain/) | [教程](https://geek-doc.cn/eda/flow-yosys-custom-pass-chain.html) | 见 README |
| 综合实验 | [Yosys 综合入门：一份计数器 RTL 综合后变成了什么（yosys-first-lesson）](./yosys-first-lesson/) | [教程](https://geek-doc.cn/eda/onboarding/yosys-first-lesson.html) | 见 README |
| 综合实验 | [yosys-hierarchy-check-fail](./yosys-hierarchy-check-fail/) | [教程](https://geek-doc.cn/eda/ts-yosys-hierarchy-check-fail.html) | 见 README |
| 综合实验 | [yosys-memory-not-inferred](./yosys-memory-not-inferred/) | [教程](https://geek-doc.cn/eda/ts-yosys-memory-not-inferred.html) | 见 README |
| 综合实验 | [yosys-proc-dlatch-inferred](./yosys-proc-dlatch-inferred/) | [教程](https://geek-doc.cn/eda/ts-yosys-proc-dlatch-inferred.html) | 见 README |
| 综合实验 | [yosys-proc-dlatch-select-audit](./yosys-proc-dlatch-select-audit/) | [教程](https://geek-doc.cn/chip-design/intermediate/yosys-proc-dlatch-select-audit.html) | 日志/数据 + 图/波形 |
| 综合实验 | [Yosys read_verilog 与 hierarchy 顶层检查最小实验](./yosys-read-hierarchy-top-check/) | [教程](https://geek-doc.cn/chip-design/intermediate/yosys-read-hierarchy-top-check.html) | 日志/数据 |
| 综合实验 | [yosys-read-verilog-include：Yosys include 文件找不到（Can't open include file）复现与修复](./yosys-read-verilog-include/) | [教程](https://geek-doc.cn/eda/ts-yosys-read-verilog-include.html) | 见 README |
| 综合实验 | [Yosys sat 形式证明实验](./yosys-sat-proof/) | [教程](https://geek-doc.cn/eda/flow-yosys-sat-proof.html) | 见 README |
| 综合实验 | [yosys-stat-area-zero](./yosys-stat-area-zero/) | [教程](https://geek-doc.cn/eda/ts-yosys-stat-area-zero.html) | 见 README |
| 综合实验 | [yosys-synth-top-not-set](./yosys-synth-top-not-set/) | [教程](https://geek-doc.cn/eda/ts-yosys-synth-top-not-set.html) | 见 README |
| 综合实验 | [Yosys 综合流程与 stat 报告解读（yosys-synthesis-flow-report）](./yosys-synthesis-flow-report/) | [教程](https://geek-doc.cn/chip-design/beginner/yosys-synthesis-flow-report.html) | output/ |
| 综合实验 | [yosys-warning-multiple-drivers](./yosys-warning-multiple-drivers/) | [教程](https://geek-doc.cn/eda/ts-yosys-warning-multiple-drivers.html) | 见 README |
| 综合实验 | [yosys-warning-undriven](./yosys-warning-undriven/) | [教程](https://geek-doc.cn/eda/ts-yosys-warning-undriven.html) | 见 README |
| EDA 流程实操 | [flow-cocotb-coroutines](./flow-cocotb-coroutines/) | [教程](https://geek-doc.cn/eda/flow-cocotb-coroutines.html) | 见 README |
| EDA 流程实操 | [flow-cocotb-first-test](./flow-cocotb-first-test/) | [教程](https://geek-doc.cn/eda/flow-cocotb-first-test.html) | 见 README |
| EDA 流程实操 | [flow-cocotb-makefile-flow](./flow-cocotb-makefile-flow/) | [教程](https://geek-doc.cn/eda/flow-cocotb-makefile-flow.html) | 见 README |
| EDA 流程实操 | [flow-cocotb-random-seed](./flow-cocotb-random-seed/) | [教程](https://geek-doc.cn/eda/flow-cocotb-random-seed.html) | 见 README |
| EDA 流程实操 | [开源 EDA 环境搭建（Docker 镜像一行起）](./flow-eda-env-docker-setup/) | [教程](https://geek-doc.cn/chip-design/beginner/flow-eda-env-docker-setup.html) | 见 README |
| EDA 流程实操 | [flow-git-rtl-versioning](./flow-git-rtl-versioning/) | [教程](https://geek-doc.cn/eda/flow-git-rtl-versioning.html) | 见 README |
| EDA 流程实操 | [flow-gtkwave-scripting](./flow-gtkwave-scripting/) | [教程](https://geek-doc.cn/eda/flow-gtkwave-scripting.html) | 见 README |
| EDA 流程实操 | [flow-gtkwave-vcd-analysis](./flow-gtkwave-vcd-analysis/) | [教程](https://geek-doc.cn/eda/flow-gtkwave-vcd-analysis.html) | 日志/数据 |
| EDA 流程实操 | [iCE40 Makefile 可复现流程实验](./flow-ice40-makefile-reproducible-chain/) | [教程](https://geek-doc.cn/chip-design/beginner/flow-ice40-makefile-reproducible-chain.html) | 日志/数据 |
| EDA 流程实操 | [Icarus Verilog command file 相对路径复现实验](./flow-iverilog-command-file-relative-paths/) | [教程](https://geek-doc.cn/eda/flow-iverilog-command-file-relative-paths.html) | 日志/数据 |
| EDA 流程实操 | [iverilog 编译选项实战实验](./flow-iverilog-compile-flags/) | [教程](https://geek-doc.cn/eda/flow-iverilog-compile-flags.html) | 见 README |
| EDA 流程实操 | [flow-iverilog-first-simulation：iverilog 第一次仿真最小完整流程](./flow-iverilog-first-simulation/) | [教程](https://geek-doc.cn/chip-design/beginner/flow-iverilog-first-simulation.html) | 见 README |
| EDA 流程实操 | [iverilog -g2012 SystemVerilog 子集支持矩阵探针](./flow-iverilog-g2012-sv/) | [教程](https://geek-doc.cn/eda/flow-iverilog-g2012-sv.html) | 见 README |
| EDA 流程实操 | [Icarus Verilog include 搜索顺序最小实验](./flow-iverilog-include-path-search-order/) | [教程](https://geek-doc.cn/eda/flow-iverilog-include-path-search-order.html) | 日志/数据 |
| EDA 流程实操 | [iverilog 多文件工程组织：最小三模块实验](./flow-iverilog-multi-file-project/) | [教程](https://geek-doc.cn/eda/flow-iverilog-multi-file-project.html) | 见 README |
| EDA 流程实操 | [flow-iverilog-regression-script](./flow-iverilog-regression-script/) | [教程](https://geek-doc.cn/eda/flow-iverilog-regression-script.html) | 见 README |
| EDA 流程实操 | [flow-iverilog-sdf-post-sim](./flow-iverilog-sdf-post-sim/) | [教程](https://geek-doc.cn/eda/flow-iverilog-sdf-post-sim.html) | 见 README |
| EDA 流程实操 | [Icarus Verilog VCD 记录窗口实验](./flow-iverilog-vcd-dumpoff-dumpon-window/) | [教程](https://geek-doc.cn/eda/flow-iverilog-vcd-dumpoff-dumpon-window.html) | 日志/数据 + 图/波形 |
| EDA 流程实操 | [flow-iverilog-vcd-to-gtkwave](./flow-iverilog-vcd-to-gtkwave/) | [教程](https://geek-doc.cn/eda/flow-iverilog-vcd-to-gtkwave.html) | 见 README |
| EDA 流程实操 | [Magic 版图参数提取到 SPICE：nMOS 最小单元](./flow-magic-parasitic-extraction/) | [教程](https://geek-doc.cn/eda/flow-magic-parasitic-extraction.html) | 见 README |
| EDA 流程实操 | [flow-make-hardware-project](./flow-make-hardware-project/) | [教程](https://geek-doc.cn/eda/flow-make-hardware-project.html) | 见 README |
| EDA 流程实操 | [Netgen LVS 正常报告与属性对照实验](./flow-netgen-lvs-report-reading/) | [教程](https://geek-doc.cn/eda/flow-netgen-lvs-report-reading.html) | 日志/数据 |
| EDA 流程实操 | [nextpnr-ice40 命令行参数与双器件族实验](./flow-nextpnr-ice40-cli-options/) | [教程](https://geek-doc.cn/eda/flow-nextpnr-ice40-cli-options.html) | 日志/数据 |
| EDA 流程实操 | [nextpnr-iCE40 布局种子扫描实验](./flow-nextpnr-ice40-seed-sweep/) | [教程](https://geek-doc.cn/eda/flow-nextpnr-ice40-seed-sweep.html) | 日志/数据 |
| EDA 流程实操 | [ngspice AC 小信号与三档电阻扫描](./flow-ngspice-ac-step-sweep/) | [教程](https://geek-doc.cn/eda/flow-ngspice-ac-step-sweep.html) | 日志/数据 |
| EDA 流程实操 | [ngspice 第一次 DC 与瞬态仿真](./flow-ngspice-first-dc-tran/) | [教程](https://geek-doc.cn/eda/flow-ngspice-first-dc-tran.html) | 日志/数据 |
| EDA 流程实操 | [flow-ngspice-monte-carlo-corner](./flow-ngspice-monte-carlo-corner/) | [教程](https://geek-doc.cn/eda/flow-ngspice-monte-carlo-corner.html) | 日志/数据 |
| EDA 流程实操 | [flow-openroad-congestion-tuning](./flow-openroad-congestion-tuning/) | [教程](https://geek-doc.cn/eda/flow-openroad-congestion-tuning.html) | 日志/数据 |
| EDA 流程实操 | [OpenROAD 布局 RC、全局布线 SPEF 与回读对照](./flow-openroad-extract-rc-delay/) | [教程](https://geek-doc.cn/eda/flow-openroad-extract-rc-delay.html) | 日志/数据 |
| EDA 流程实操 | [flow-openroad-macro-placement](./flow-openroad-macro-placement/) | [教程](https://geek-doc.cn/eda/flow-openroad-macro-placement.html) | 见 README |
| EDA 流程实操 | [OpenROAD ODB 数据库脚本化实验](./flow-openroad-odb-scripting/) | [教程](https://geek-doc.cn/eda/flow-openroad-odb-scripting.html) | 见 README |
| EDA 流程实操 | [OpenROAD SAIF 功耗分析实验](./flow-openroad-power-report/) | [教程](https://geek-doc.cn/eda/flow-openroad-power-report.html) | 图/波形 + 日志/数据 |
| EDA 流程实操 | [flow-openroad-repair-timing-loop](./flow-openroad-repair-timing-loop/) | [教程](https://geek-doc.cn/eda/flow-openroad-repair-timing-loop.html) | 见 README |
| EDA 流程实操 | [flow-opensta-clock-gating-check](./flow-opensta-clock-gating-check/) | [教程](https://geek-doc.cn/eda/flow-opensta-clock-gating-check.html) | 见 README |
| EDA 流程实操 | [flow-opensta-false-multicycle-path](./flow-opensta-false-multicycle-path/) | [教程](https://geek-doc.cn/eda/flow-opensta-false-multicycle-path.html) | 日志/数据 |
| EDA 流程实操 | [flow-opensta-first-sta](./flow-opensta-first-sta/) | [教程](https://geek-doc.cn/eda/flow-opensta-first-sta.html) | 见 README |
| EDA 流程实操 | [flow-opensta-fix-negative-slack](./flow-opensta-fix-negative-slack/) | [教程](https://geek-doc.cn/eda/flow-opensta-fix-negative-slack.html) | 见 README |
| EDA 流程实操 | [Yosys 网表接 OpenSTA 的衔接流程（最小可复现实验）](./flow-opensta-from-yosys-netlist/) | [教程](https://geek-doc.cn/eda/flow-opensta-from-yosys-netlist.html) | 见 README |
| EDA 流程实操 | [flow-opensta-generated-clock](./flow-opensta-generated-clock/) | [教程](https://geek-doc.cn/eda/flow-opensta-generated-clock.html) | 日志/数据 |
| EDA 流程实操 | [flow-opensta-io-budget-virtual-clock](./flow-opensta-io-budget-virtual-clock/) | [教程](https://geek-doc.cn/eda/flow-opensta-io-budget-virtual-clock.html) | 日志/数据 |
| EDA 流程实操 | [flow-opensta-multi-corner](./flow-opensta-multi-corner/) | [教程](https://geek-doc.cn/eda/flow-opensta-multi-corner.html) | 见 README |
| EDA 流程实操 | [flow-opensta-qor-report-script](./flow-opensta-qor-report-script/) | [教程](https://geek-doc.cn/eda/flow-opensta-qor-report-script.html) | 日志/数据 |
| EDA 流程实操 | [flow-opensta-report-checks-reading](./flow-opensta-report-checks-reading/) | [教程](https://geek-doc.cn/eda/flow-opensta-report-checks-reading.html) | 见 README |
| EDA 流程实操 | [flow-opensta-report-formats](./flow-opensta-report-formats/) | [教程](https://geek-doc.cn/eda/flow-opensta-report-formats.html) | 见 README |
| EDA 流程实操 | [flow-opensta-sdc-writing](./flow-opensta-sdc-writing/) | [教程](https://geek-doc.cn/eda/flow-opensta-sdc-writing.html) | 见 README |
| EDA 流程实操 | [flow-tcl-basics-eda](./flow-tcl-basics-eda/) | [教程](https://geek-doc.cn/eda/flow-tcl-basics-eda.html) | 见 README |
| EDA 流程实操 | [Verilator 断言开启流程最小实验](./flow-verilator-assert/) | [教程](https://geek-doc.cn/eda/flow-verilator-assert.html) | 见 README |
| EDA 流程实操 | [Verilator --binary 与 --cc 两种仿真模式对照实验](./flow-verilator-binary-mode/) | [教程](https://geek-doc.cn/eda/flow-verilator-binary-mode.html) | 见 README |
| EDA 流程实操 | [Verilator --cc 编译仿真最小实验](./flow-verilator-cc-simulation/) | [教程](https://geek-doc.cn/eda/flow-verilator-cc-simulation.html) | 见 README |
| EDA 流程实操 | [Verilator 覆盖率收集流程实验（行/分支/翻转覆盖）](./flow-verilator-coverage/) | [教程](https://geek-doc.cn/eda/flow-verilator-coverage.html) | 见 README |
| EDA 流程实操 | [Verilator 多轮覆盖率合并与 CI 阈值门禁实验](./flow-verilator-coverage-merge-gate/) | [教程](https://geek-doc.cn/eda/flow-verilator-coverage-merge-gate.html) | 日志/数据 |
| EDA 流程实操 | [Verilator DPI-C 双端队列记分板实验](./flow-verilator-dpi-c-queue-scoreboard/) | [教程](https://geek-doc.cn/eda/flow-verilator-dpi-c-queue-scoreboard.html) | 见 README |
| EDA 流程实操 | [Verilator 层次化编译（--hierarchical）对比实验](./flow-verilator-hierarchical/) | [教程](https://geek-doc.cn/eda/flow-verilator-hierarchical.html) | 见 README |
| EDA 流程实操 | [flow-verilator-into-ci](./flow-verilator-into-ci/) | [教程](https://geek-doc.cn/eda/flow-verilator-into-ci.html) | 见 README |
| EDA 流程实操 | [flow-verilator-lint-first](./flow-verilator-lint-first/) | [教程](https://geek-doc.cn/eda/flow-verilator-lint-first.html) | 见 README |
| EDA 流程实操 | [flow-verilator-lint-waiver-management](./flow-verilator-lint-waiver-management/) | [教程](https://geek-doc.cn/eda/flow-verilator-lint-waiver-management.html) | 日志/数据 |
| EDA 流程实操 | [Verilator 多线程仿真（--threads 1/2/4）对照实验](./flow-verilator-multithread/) | [教程](https://geek-doc.cn/eda/flow-verilator-multithread.html) | 见 README |
| EDA 流程实操 | [Verilator 有符号性 lint 矩阵实验](./flow-verilator-signedness-lint-matrix/) | [教程](https://geek-doc.cn/eda/flow-verilator-signedness-lint-matrix.html) | 日志/数据 |
| EDA 流程实操 | [flow-verilator-timing-model](./flow-verilator-timing-model/) | [教程](https://geek-doc.cn/eda/flow-verilator-timing-model.html) | 见 README |
| EDA 流程实操 | [Verilator 波形导出 FST/VCD 最小实验](./flow-verilator-wave-fst/) | [教程](https://geek-doc.cn/eda/flow-verilator-wave-fst.html) | 见 README |
| EDA 流程实操 | [Verilator --x-initial 三档与唯一初值实验](./flow-verilator-x-initial-unique-compare/) | [教程](https://geek-doc.cn/eda/flow-verilator-x-initial-unique-compare.html) | 日志/数据 |
| EDA 流程实操 | [flow-yosys-abc-mapping](./flow-yosys-abc-mapping/) | [教程](https://geek-doc.cn/eda/flow-yosys-abc-mapping.html) | 日志/数据 |
| EDA 流程实操 | [flow-yosys-check-command](./flow-yosys-check-command/) | [教程](https://geek-doc.cn/eda/flow-yosys-check-command.html) | 见 README |
| EDA 流程实操 | [flow-yosys-equiv-check](./flow-yosys-equiv-check/) | [教程](https://geek-doc.cn/eda/flow-yosys-equiv-check.html) | 见 README |
| EDA 流程实操 | [flow-yosys-first-synth](./flow-yosys-first-synth/) | [教程](https://geek-doc.cn/eda/flow-yosys-first-synth.html) | 见 README |
| EDA 流程实操 | [Yosys flatten 前后对照实验](./flow-yosys-flatten-hierarchy/) | [教程](https://geek-doc.cn/eda/flow-yosys-flatten-hierarchy.html) | 见 README |
| EDA 流程实操 | [Yosys write_json 下游 QoR 统计](./flow-yosys-json-qor-script/) | [教程](https://geek-doc.cn/eda/flow-yosys-json-qor-script.html) | 日志/数据 |
| EDA 流程实操 | [flow-yosys-memory-inference](./flow-yosys-memory-inference/) | [教程](https://geek-doc.cn/eda/flow-yosys-memory-inference.html) | 日志/数据 |
| EDA 流程实操 | [flow-yosys-script-file](./flow-yosys-script-file/) | [教程](https://geek-doc.cn/eda/flow-yosys-script-file.html) | 见 README |
| EDA 流程实操 | [flow-yosys-stat-report-reading](./flow-yosys-stat-report-reading/) | [教程](https://geek-doc.cn/eda/flow-yosys-stat-report-reading.html) | 见 README |
| EDA 流程实操 | [flow-yosys-synth-command-anatomy](./flow-yosys-synth-command-anatomy/) | [教程](https://geek-doc.cn/eda/flow-yosys-synth-command-anatomy.html) | 日志/数据 |
| EDA 流程实操 | [Yosys synth_ecp5 到 JSON 的对照实验](./flow-yosys-synth-ecp5-json/) | [教程](https://geek-doc.cn/eda/flow-yosys-synth-ecp5-json.html) | 日志/数据 |
| EDA 流程实操 | [flow-yosys-synth-ice40：iCE40 RTL 到比特流最小链路](./flow-yosys-synth-ice40/) | [教程](https://geek-doc.cn/eda/flow-yosys-synth-ice40.html) | 见 README |
| EDA 流程实操 | [flow-yosys-write-netlist](./flow-yosys-write-netlist/) | [教程](https://geek-doc.cn/eda/flow-yosys-write-netlist.html) | 日志/数据 |
| OpenSTA / 时序分析 | [OpenSTA create_clock 与 report_checks 最小完整流程（opensta-create-clock-report）](./opensta-create-clock-report/) | [教程](https://geek-doc.cn/chip-design/beginner/opensta-create-clock-report.html) | output/ |
| OpenSTA / 时序分析 | [OpenSTA 异步时钟：set_false_path 与 set_clock_groups 对照（opensta-false-path-async-clock）](./opensta-false-path-async-clock/) | [教程](https://geek-doc.cn/chip-design/intermediate/opensta-false-path-async-clock.html) | output/ |
| OpenSTA / 时序分析 | [OpenSTA set_input_delay / set_output_delay 对照实验（opensta-input-output-delay）](./opensta-input-output-delay/) | [教程](https://geek-doc.cn/chip-design/intermediate/opensta-input-output-delay.html) | output/ |
| OpenSTA / 时序分析 | [OpenSTA 多周期路径 set_multicycle_path 对照实验（opensta-multicycle-path-example）](./opensta-multicycle-path-example/) | [教程](https://geek-doc.cn/chip-design/intermediate/opensta-multicycle-path-example.html) | output/ |
| OpenSTA / 时序分析 | [STA setup 检查原理：逐行读一份完整报告（sta-setup-check-principle-opensta）](./sta-setup-check-principle-opensta/) | [教程](https://geek-doc.cn/chip-design/beginner/sta-setup-check-principle-opensta.html) | output/ |
| Vivado / XSim / XDC | [vivado-ambiguous-clock：多时钟 always 综合报错复现](./vivado-ambiguous-clock/) | [教程](https://geek-doc.cn/eda/ts-vivado-synth-8-91-ambiguous-clock.html) | 日志/数据 |
| Vivado / XSim / XDC | [vivado-axi-stream-backpressure](./vivado-axi-stream-backpressure/) | [教程](https://geek-doc.cn/fpga/intermediate/vivado-axi-stream-backpressure.html) | 日志/数据 |
| Vivado / XSim / XDC | [vivado-bram-read-during-write](./vivado-bram-read-during-write/) | [教程](https://geek-doc.cn/fpga/intermediate/vivado-bram-read-during-write.html) | 日志/数据 |
| Vivado / XSim / XDC | [vivado-cli-batch-sim — Vivado 命令行批处理仿真（无 GUI）](./vivado-cli-batch-sim/) | [教程](https://geek-doc.cn/fpga/intermediate/vivado-cli-batch-sim.html) | 日志/数据 |
| Vivado / XSim / XDC | [vivado-clock-wizard-mmc](./vivado-clock-wizard-mmc/) | [教程](https://geek-doc.cn/fpga/intermediate/vivado-clock-wizard-mmc.html) | 日志/数据 |
| Vivado / XSim / XDC | [vivado-drc-nstd-ucio：Vivado DRC NSTD-1/UCIO-1 复现](./vivado-drc-nstd-ucio/) | [教程](https://geek-doc.cn/fpga/beginner/ts-vivado-drc-nstd-1-ucio-1-bitstream.html) | 日志/数据 |
| Vivado / XSim / XDC | [vivado-dsp48-pipeline-timing](./vivado-dsp48-pipeline-timing/) | [教程](https://geek-doc.cn/fpga/intermediate/vivado-dsp48-pipeline-timing.html) | 日志/数据 |
| Vivado / XSim / XDC | [vivado-fifo-generator-ip](./vivado-fifo-generator-ip/) | [教程](https://geek-doc.cn/fpga/intermediate/vivado-fifo-generator-ip.html) | 日志/数据 |
| Vivado / XSim / XDC | [vivado-force-not-supported：force/release 综合报错复现](./vivado-force-not-supported/) | [教程](https://geek-doc.cn/eda/ts-vivado-synth-8-27-force-not-supported.html) | 日志/数据 |
| Vivado / XSim / XDC | [vivado-fsm-encoding-qor](./vivado-fsm-encoding-qor/) | [教程](https://geek-doc.cn/fpga/intermediate/vivado-fsm-encoding-qor.html) | 日志/数据 |
| Vivado / XSim / XDC | [vivado-incremental-compile](./vivado-incremental-compile/) | [教程](https://geek-doc.cn/fpga/intermediate/vivado-incremental-compile.html) | 日志/数据 |
| Vivado / XSim / XDC | [vivado-index-out-of-range：Vivado 位选越界告警复现](./vivado-index-out-of-range/) | [教程](https://geek-doc.cn/eda/ts-vivado-synth-8-324-index-out-of-range.html) | 日志/数据 |
| Vivado / XSim / XDC | [vivado-inferred-latch：Vivado 推断锁存器复现](./vivado-inferred-latch/) | [教程](https://geek-doc.cn/fpga/beginner/ts-vivado-synth-8-327-inferred-latch.html) | 日志/数据 |
| Vivado / XSim / XDC | [vivado-multi-driver：Vivado 2017.4 多驱动复现](./vivado-multi-driver/) | [教程](https://geek-doc.cn/fpga/beginner/ts-vivado-synth-8-3352-multiple-driver.html) | 日志/数据 |
| Vivado / XSim / XDC | [vivado-named-port-not-exist：例化命名端口不存在复现](./vivado-named-port-not-exist/) | [教程](https://geek-doc.cn/eda/ts-vivado-synth-8-448-named-port-not-exist.html) | 日志/数据 |
| Vivado / XSim / XDC | [vivado-part-not-installed：Vivado 指定器件未安装复现](./vivado-part-not-installed/) | [教程](https://geek-doc.cn/fpga/beginner/ts-vivado-part-not-installed.html) | 日志/数据 |
| Vivado / XSim / XDC | [vivado-rtl-to-bitstream-webpack](./vivado-rtl-to-bitstream-webpack/) | [教程](https://geek-doc.cn/fpga/beginner/exp-vivado-rtl-to-bitstream-webpack.html) | 见 README |
| Vivado / XSim / XDC | [vivado-set-property-empty：Vivado set_property 空对象复现](./vivado-set-property-empty/) | [教程](https://geek-doc.cn/fpga/beginner/ts-vivado-common-17-55-set-property.html) | 日志/数据 |
| Vivado / XSim / XDC | [vivado-utilization-report-read — 综合后资源利用率报告怎么读](./vivado-utilization-report-read/) | [教程](https://geek-doc.cn/fpga/beginner/vivado-utilization-report-read.html) | 日志/数据 |
| Vivado / XSim / XDC | [vivado-vs-quartus-rtl-qor](./vivado-vs-quartus-rtl-qor/) | [教程](https://geek-doc.cn/fpga/intermediate/vivado-vs-quartus-rtl-qor.html) | 日志/数据 |
| Vivado / XSim / XDC | [vivado-xdc-timing-compare](./vivado-xdc-timing-compare/) | [教程](https://geek-doc.cn/fpga/intermediate/exp-vivado-xdc-constraints-template.html) | 见 README |
| Vivado / XSim / XDC | [vivado-xpm-cdc-synchronizer](./vivado-xpm-cdc-synchronizer/) | [教程](https://geek-doc.cn/fpga/intermediate/vivado-xpm-cdc-synchronizer.html) | 日志/数据 |
| Vivado / XSim / XDC | [vivado-xsim-design-unit](./vivado-xsim-design-unit/) | [教程](https://geek-doc.cn/fpga/beginner/ts-vivado-xsim-design-unit.html) | 见 README |
| Vivado / XSim / XDC | [vivado-xsim-timescale：XSIM 43-4099 timescale 不一致复现](./vivado-xsim-timescale/) | [教程](https://geek-doc.cn/fpga/beginner/ts-xsim-elab-timescale.html) | 图/波形 + 日志/数据 |
| Vivado / XSim / XDC | [xsim-dump-vcd-offline — 批处理 dump VCD，离线看波形](./xsim-dump-vcd-offline/) | [教程](https://geek-doc.cn/fpga/beginner/xsim-dump-vcd-offline.html) | 图/波形 + 日志/数据 |
