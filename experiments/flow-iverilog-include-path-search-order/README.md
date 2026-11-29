# Icarus Verilog include 搜索顺序最小实验

**对应教程**：https://geek-doc.cn/eda/flow-iverilog-include-path-search-order.html （教程上线后生效）

这个实验用三份同名、同接口但宏值不同的 `config.svh`，验证 Icarus Verilog 13.0 对双引号裸文件名 include 的实际搜索顺序。测试台打印 `HEADER_ID` 和 `HEADER_PATH`，并检查编译、仿真退出码，因此不会把“编译成功”误当成“包含正确”。

## 运行

```bash
make run
# 或
bash run.sh
```

脚本不需要 root 权限，编译产物写入 `.build/`。`results/run1.log` 是本次在 macOS、Icarus Verilog 13.0 (stable) (v13_0) 下运行的完整记录。

## 文件布局

| 文件 | HEADER_ID | 共同接口 |
|---|---:|---|
| `rtl/config.svh` | 11 | `CFG_WIDTH=8` |
| `include_a/config.svh` | 22 | `CFG_WIDTH=8` |
| `include_b/config.svh` | 33 | `CFG_WIDTH=8` |

`rtl/tb_include.sv` 只写 `` `include "config.svh"``，由脚本改变 cwd 和 `-I`，不为某个用例修改源码。

## 实测结论

| 用例 | 实际命中或结果 |
|---|---|
| 根目录，无 `-I` | 退出 1，`config.svh` 未找到 |
| `rtl/` 为 cwd，无 `-I` | 11 |
| `include_a/` 为 cwd，源文件在 `../rtl/` | 22 |
| 根目录，`-Irtl -Iinclude_a -Iinclude_b` | 11 |
| 根目录，`-Iinclude_a -Irtl -Iinclude_b` | 22 |
| 根目录，`-Iinclude_b -Iinclude_a -Irtl` | 33 |
| `rtl/` 为 cwd，`-I../include_a -I../include_b` | 11 |
| 只有错误路径 `-Idoes-not-exist` | 退出 1，无新 `.vvp` |
| 错误路径后再给 `-Iinclude_a` | 22 |

在所测版本中，cwd 的同名头先于这些 `-I`；cwd 没有目标文件时，多个 `-I` 按书写顺序取首个命中。源文件所在目录不会因为包含关系自动获得优先级，只有它同时是 cwd，或被显式写进 `-I` 时才可见。

脚本还把构建入口统一切到实验根目录，从根目录、`/tmp` 和 `rtl/` 三个调用位置运行同一构建。三次都命中 33，预处理文本 SHA-256 都是 `9824858ace524cccf4a4a6efd4207c5fac20e8a90d6925ca7cf7d35e78a8c08a`。

## 结论边界

结论只覆盖 Icarus Verilog 13.0、双引号包裹的裸文件名 `` `include "config.svh"`` 和本脚本的目录布局。嵌套 include、带路径 include、其他语言标准模式、其他模拟器与综合器需要分别验证。这里的“确定性”指头文件选择、预处理文本和仿真结果确定，不声称 `.vvp` 文件逐字节可复现。
