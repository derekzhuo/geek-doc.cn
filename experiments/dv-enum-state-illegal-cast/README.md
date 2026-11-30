# enum 状态非法转换与恢复检查

**对应教程**：https://geek-doc.cn/chip-design/verification/dv-enum-state-illegal-cast.html（上线后生效）

## 实验内容

`fsm.sv` 定义四个合法枚举状态和四个非法二态编码。Icarus 测试台覆盖合法静态转换、非法静态转换、`force/release` 与 X 注入；独立 Node 检查器按自己的状态表逐字段核对 CSV。

编译宏 `BUG_NO_RECOVERY` 将 `default` 恢复改成保持。脚本要求正常、故障、恢复三次原始仿真退出码为 0、1、0，逐字核对六条目标故障诊断，并检查故障恰好落在四个非法 cast、一次 force 和一次 X 场景；恢复结果与正常基线逐字一致。十个场景各含六项检查，包括非法当拍与恢复后的输出。

Verilator 5.054 通过 C++ 驱动器补跑四个非法静态转换，同时启用 DUT 内 `illegal |=> IDLE` 并发断言。最后一个场景后额外推进一拍以结算断言；另有专用负向构建让断言自身以 `SVA_RECOVERY_FAILED` 和退出 1 抓出未恢复。这里的注入使用专用测试端口，不是四态 force。

## 复现

需要 Icarus Verilog 13.0、Verilator 5.054、Node.js 和支持 C++17 的编译器。

```bash
make run
```

所有编译和仿真产物写入 `.build/`。`normal`、`fault`、`recovery` 子目录分别保留原始日志与 CSV，`verilator/vvp.log` 保留补验输出。`make clean` 删除这些可重建文件。

```bash
bash test-evidence-guards.sh
```

该回归分别验证四次断言恢复已结算、断言专用负向对照有效、非法当拍 `done` 故障由 `cast_done_safe` 捕获，以及被清空的故障日志会以 `FAULT_LOG_FAIL` 拒绝。
