# parameter 位宽、深度与地址宽合法域实验

**对应教程**：https://geek-doc.cn/chip-design/verification/dv-parameter-width-illegal-config.html（上线后生效）

这组实验用 Icarus Verilog 检查参数化存储器的合法域。五组合法配置执行写入后读回，五组非法配置必须由工具编译诊断或模块自检明确拒绝。

## 复现

需要 `iverilog`、`vvp`、Node.js 和支持 Bash 的环境：

```bash
make run
```

`run.sh` 每轮先清除上一轮的分项日志和状态表，再记录命令、原始诊断和退出码，不判断合法集或非法集是否通过。`validate_results.mjs` 读取 `cases.json`、本轮逐项日志和 `status.tsv`，独立核对合法配置的功能结果与非法配置的拒绝来源。缺失日志或检查失败时返回非零。

## 文件

- `param_mem.sv`：参数化存储器及仿真 0 时刻参数自检。
- `tb_param_mem.sv`：写入全部地址后读回，使用四态精确比较。
- `cases.json`：合法域样本、非法样本及预期拒绝原因。
- `run.sh`：逐项编译、仿真并保存原始输出。
- `validate_results.mjs`：独立结果检查器。
- `results/`：本次运行的分项日志与退出码。
- `run1.log`：同一次 `make run` 的完整原始输出。

`initial` 自检属于仿真 0 时刻防线，不是编译期或 elaboration 系统断言。若 `iverilog` 已非零退出，检查器将其归类为工具诊断；只有编译成功且仿真日志含精确 `CONFIG_REJECT` 原因时，才归类为模块自检拒绝。
