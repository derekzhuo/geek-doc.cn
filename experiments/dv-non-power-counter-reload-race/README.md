# 模10计数器同拍优先级自检

**对应教程**：https://geek-doc.cn/chip-design/verification/dv-non-power-counter-reload-race.html

本实验验证同步高有效复位、同步装载、计数使能与终端值回卷的优先级。正常规格为`rst > load > en > hold`，`load_value=10..15`时装入0；使能计数时9回0、0至8加1，非法当前态也回0。

## 运行

需要Icarus Verilog与Python 3，只使用Python标准库：

```bash
python3 run.py
```

也可以执行`make run`。脚本在系统临时目录生成向量和编译产物，退出时自动清理。`logs/normal.log`与`logs/fault.log`保存原始仿真输出。

## 覆盖范围

9个定向拍展示复位、装载、回卷、保持、装载与使能同拍、非法装载等关键行为。随后对10个合法初态、16个装载值和8种`rst/load/en`组合做1280个目标拍检查；每个目标拍之前用复位拍和装载拍建立初态，总比较3849拍。参考模型只使用接口输入和自身历史状态。

故障编译开关`BUG_RELOAD_RACE`仅在旧计数值为9且`en=1`时，把回卷分支提前到装载之前。预期产生9个目标拍错误，原始`vvp`返回1；外层脚本同时核对精确错误合计与`DIAG reload_race`，避免把编译错误等异常当成预期故障。装载值0和10至15正常也回0，因此不会区分这个故障。

## 文件

- `mod10_counter.sv`：正常RTL与条件编译故障分支。
- `gen_stimulus.py`：独立参考模型和向量生成器。
- `tb_mod10_counter.sv`：驱动、四态比较与固定诊断。
- `run.py`：编译、运行、退出状态和日志签名校验。
- `logs/`：正常版与故障版的真实运行记录。
