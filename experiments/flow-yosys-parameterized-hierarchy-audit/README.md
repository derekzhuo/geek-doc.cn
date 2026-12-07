# flow-yosys-parameterized-hierarchy-audit

**对应教程**：https://geek-doc.cn/eda/flow-yosys-parameterized-hierarchy-audit.html

用 Yosys 0.33 的 `hierarchy` pass 审计参数化层次设计：同一个带 `parameter WIDTH` 的寄存器模块 `delay_reg` 被顶层以 WIDTH=4/8/16 例化三次，再放一个无人例化的 `orphan_unused` 模块，观察派生模块命名、参数落地与未用模块清理。

## 设计文件

| 文件 | 内容 |
|---|---|
| `delay_reg.v` | 参数化使能同步复位寄存器，`parameter integer WIDTH = 8`，端口位宽随参数变化 |
| `top.v` | 例化 `u4`（WIDTH=4）、`u8`（WIDTH=8）、`u16`（WIDTH=16），输出零扩展到 16 位 |
| `orphan.v` | 自由翻转的 `orphan_unused`，设计中没有任何地方例化它 |

## 观察点

| 现象 | 日志证据 |
|---|---|
| 每个参数值派生独立模块，命名为 `$paramod\delay_reg\WIDTH=s32'...`（32 位二进制常量，0100/1000/10000 对应 4/8/16） | `hierarchy` 输出的 `Generating RTLIL representation for module ...` 三行 |
| 派生模块端口位宽与参数一致：q[3:0]、q[7:0]、q[15:0] | `select -list` 与 `stat` 各模块段落 |
| 指定 `-top top` 后，`orphan_unused` 与通用模板 `delay_reg` 均被移除 | `Removing unused module ...` 两行 |
| 不带 `-top` 时参数照样派生，但不做裁剪，四个模块全部保留 | 模式 1 的 `select -list` |
| `-top` 指向不存在的模块直接报错，进程退出码 1 | `ERROR: Module 'nonexistent_top' not found!` |

## 复现

需要 Docker 镜像 `geek-eda:0.4-flow`（Yosys 0.33 + Icarus Verilog 12.0）：

```bash
# 显式 top 的完整审计（hierarchy + stat + select 清单）
docker run --rm -v "$PWD":/work -w /work geek-eda:0.4-flow bash run-green.sh

# 三种 top 处理方式对比（含错误 top 的退出码）
docker run --rm -v "$PWD":/work -w /work geek-eda:0.4-flow bash run-modes.sh
```

宿主机装了 Yosys 0.33 也可以直接 `make green` / `make modes`。
