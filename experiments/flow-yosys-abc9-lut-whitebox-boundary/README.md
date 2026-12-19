# Yosys ABC9 LUT 与 box 边界实验

**对应教程**：https://geek-doc.cn/eda/flow-yosys-abc9-lut-whitebox-boundary.html（文章上线后可访问）

这组实验使用同一份组合逻辑，观察 Yosys 0.33 中基础 `abc` 与 `abc9 -lut` 的输出差异，并分别检查自定义 whitebox、显式 box library、blackbox 和未解析模块的处理边界。

## 环境

- Yosys 0.33；其他版本会被 `run.sh` 拒绝。
- Python 3.9+，仅用于读取 Yosys JSON 和汇总 CSV。
- Bash。
- 可选 Docker：`make run` 默认使用本地 `geek-eda:xv6` 镜像，需事先准备；也可以通过 `IMAGE` 换成已安装上述工具的镜像。

## 复现

```bash
make run
```

不使用 Docker 时：

```bash
bash run.sh
```

在 Apple Silicon 上可保持默认 `PLATFORM=linux/amd64`；在 x86_64 Linux 上可显式设置 `PLATFORM=linux/amd64`，或修改 Makefile 中的平台变量。

脚本会清空并重建 `build/`、`logs/` 和 `results/`。`build/` 是中间网表，`logs/` 是运行时生成的 Yosys 原始输出，两者均不纳入版本管理；`results/` 中的 CSV 和文本保存本次汇总结果。

## 实验内容

1. 对 `rtl/lut_demo.v` 预处理一次，保存相同的 `lut_pre.json`。
2. 基础 `abc` 与 `abc9 -lut 1/2/3/4` 各运行三次。
3. 统计 `$lut` 总数、LUT 输入宽度分布和其他单元；基础 `abc` 的内部门级单元单独列出。
4. 对基础 `abc` 及 LUT2/3/4 的第一次结果执行 `miter` 与 SAT 等价检查。
5. 分别运行 whitebox 自动 box 准备和 `abc9 -box` 显式 box library。
6. 对显式声明的 blackbox 执行映射，比较映射前后的单元清单。
7. 对没有模块定义的 `external_macro` 执行 `hierarchy -check`，保留预期失败日志。

## 本次结果

三次重复结果一致：

| 流程 | 结果 |
|---|---|
| `abc9 -lut 1` | 三次均被 ABC 拒绝：`Incorrect LUT size (1)`，没有生成映射网表 |
| `abc9 -lut 2` | 133 个 LUT，全部为 2 输入 |
| `abc9 -lut 3` | 75 个 LUT：30 个 2 输入、45 个 3 输入 |
| `abc9 -lut 4` | 63 个 LUT：14 个 2 输入、16 个 3 输入、33 个 4 输入 |
| 基础 `abc` | 126 个内部组合门单元，不是 `$lut`，不能与上述 LUT 数直接比较 |

基础 `abc` 和 LUT2/3/4 的四组 SAT 检查均返回 `no model found: SUCCESS!`。whitebox 自动与显式 box 两种方式都保留 1 个 `custom_pass_box`，其余逻辑映射为 3 个 LUT；blackbox 映射后保留 1 个 `external_macro`，其余逻辑为 4 个 LUT。未解析模块在 `hierarchy -check` 阶段失败。

这些数字只描述当前 RTL、Yosys 版本、命令和默认脚本，不代表 FPGA 器件的实际资源利用率、时序或功耗。SAT 等价检查只覆盖 `lut_demo` 的四组映射，不覆盖 whitebox/blackbox 内部实现。

## 结果文件

- `results/lut_runs.csv`：15 次映射的状态、单元数和宽度分布。
- `results/equivalence.csv`：四组 SAT 等价检查结论。
- `results/boundary_cells.csv`：whitebox/blackbox 映射前后的单元清单。
- `results/unresolved_module.txt`：未解析模块负对照的归类。
- `logs/`：Yosys 原始输出，包括 LUT1 拒绝和 hierarchy 预期失败。
