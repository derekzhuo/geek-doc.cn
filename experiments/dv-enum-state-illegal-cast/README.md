# enum 状态非法转换与恢复检查

**对应教程**：https://geek-doc.cn/chip-design/verification/dv-enum-state-illegal-cast.html（上线后生效）

## 实验内容

`fsm.sv` 定义四个合法枚举状态和四个非法二态编码。Icarus 测试台覆盖合法静态转换、非法静态转换、`force/release` 与 X 注入；独立 Node 检查器按自己的状态表逐字段核对 CSV。

编译宏 `BUG_NO_RECOVERY` 将 `default` 恢复改成保持。脚本要求正常、故障、恢复三次原始仿真退出码为 0、非零、0，并检查故障恰好落在四个非法 cast、一次 force 和一次 X 场景；恢复结果与正常基线逐字一致。

Verilator 5.054 通过 C++ 驱动器补跑四个非法静态转换，同时启用 DUT 内 `illegal |=> IDLE` 并发断言。这里的注入使用专用测试端口，不是四态 force。

## 复现

需要 Icarus Verilog 13.0、Verilator 5.054、Node.js 和支持 C++17 的编译器。

```bash
make run
```

所有编译和仿真产物写入 `.build/`。`normal`、`fault`、`recovery` 子目录分别保留原始日志与 CSV，`verilator/vvp.log` 保留补验输出。`make clean` 删除这些可重建文件。
