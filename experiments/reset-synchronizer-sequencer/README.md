# reset-synchronizer-sequencer

分域复位释放顺序控制器（reset sequencer）的最小可复现实验包：异步断言、
同步释放、按域错拍释放（ORDER 参数选 CPU→BUS→外设或相反）、运行中局部
复位、顺序违例注入（MUTANT）被监控与功能反例双重抓出。

配套站点文章：`/soc-qemu/components/reset-synchronizer-sequencer.md`
（geek-doc.cn，Reset 同步与分域释放顺序控制）。

## 目录

- `rtl/reset_sequencer.v` — 被测设计：三域复位输出，每域 2 级同步器链
  + GAP 间隔计数 + 释放使能链（ORDER 接线），partial_req/partial_sel
  运行中局部复位，MUTANT 释放违例模式。
- `tb/tb_reset_sequencer.v` — 自校验 TB：
  - P1 异步断言：三种相位拉低 rst_a_n，同一时刻（无时钟沿）三域复位必须为低；
  - P2 分域释放：释放顺序与 ORDER 一致，相邻释放间隔 >= GAP（两种顺序各跑一遍）；
  - P3 运行中局部复位：目标域异步复位、旁观域不受影响、复位后能释放回来；
  - P4 违例注入：MUTANT 让外设域先于总线域释放，监控抓顺序违例，
    功能反例（外设请求在总线域仍处复位期间发出、永远丢失）同时被抓出；
  - 功能模型：外设域释放后发起请求，总线域出复位后才采样应答；
    请求落在复位窗口内则丢失（naive 策略），或外设等待 rstn_bus
    （readiness-gated 策略，对应"外设先释放"的合法顺序）。
- `run.sh` — 一键复跑：iverilog/vvp 四模式 → Verilator lint → Yosys check/stat。
- `results/` — 实测日志与波形（`out_m*.log`、`lint.log`、`yosys.log`、`wave.vcd`）。

## 复跑

```sh
bash run.sh
```

预期：MODE 0/1/2 输出 `RESULT=TB_PASS errors=0`，MODE 3 输出
`RESULT=VIOLATION_CAUGHT flagged=1 missed=1`。

## 环境

- Icarus Verilog 13.0（`iverilog -g2001`，参数经 `-Ptb_reset_sequencer.MODE=N` 传入）
- Verilator 5.054（lint）
- Yosys 0.47（`proc; opt; check -assert; stat`）

## 边界

功能仿真层面的组件级验证：不模拟亚稳态 MTBF（同步器链的可靠性不是本实验
的断言对象）、不做门级时序、不复现任何具体工艺的复位延迟；GAP 与域数均为
参数化教学配置。
