# Yosys read_verilog 与 hierarchy 顶层检查最小实验

**对应教程**：https://geek-doc.cn/chip-design/intermediate/yosys-read-hierarchy-top-check.html（教程上线后生效）

这个最小工程用四组独立命令观察 Yosys 0.33 的层级检查行为：缺失子模块、只有一个候选根但未指定顶层、两个候选根但未指定顶层，以及显式指定 `counter` 后的修复结果。实验只执行 `read_verilog`、`hierarchy`、`check` 和 `stat`，不进入综合映射。

## 文件

- `rtl/counter.v`：顶层计数器，例化 `tick_enable u_tick`。
- `rtl/tick_enable.v`：计数器的子模块。
- `rtl/detached.v`：不被其他模块例化的独立模块，用来制造第二个候选根。
- `run.sh`：依次运行四组命令，核对退出码和关键日志行。
- `results/`：四份单用例日志和一份完整运行记录。

## 复现

本机已安装 Yosys 时：

```bash
make run
```

使用本地 Docker 镜像时：

```bash
make docker
```

`run.sh` 对两个无 `-top` 用例的预期不是“自动选定唯一顶层”，而是 Yosys 0.33 的实际行为：命令可以返回 0，`check` 可以报告 0 个问题，但日志没有 `Top module:`，`stat` 也没有 `design hierarchy` 总计。多根场景同样不会仅因根不唯一而报错。

显式执行 `hierarchy -check -top counter` 后，日志列出 `Top module: \counter` 和 `Used module: \tick_enable`，删除不可达的 `detached`，随后 `check` 报告 0 个问题，`stat` 给出 `counter -> tick_enable` 的层级总计。

## 本次结果

环境：`geek-eda:0.5-asic`，Yosys 0.33 (git sha1 2584903a060)，2026-11-30。

| 用例 | 实际退出码 | 关键结果 |
|---|---:|---|
| `missing-module` | 1 | 缺少 `tick_enable` 定义，`hierarchy` 报 `is not part of the design` |
| `implicit-single-top` | 0 | 无 `Top module:`，只有各模块独立统计 |
| `implicit-multi-top` | 0 | `counter` 与 `detached` 都保留，无多顶层错误 |
| `explicit-fixed-top` | 0 | 顶层与依赖明确，删除 `detached`，`check` 为 0 问题，出现层级总计 |

完整原始输出见 `results/run1.log`。脚本最后打印 `REGRESSION_FAILURES=0` 和 `REGRESSION_PASS`，表示四组实际行为都与上述断言一致。
