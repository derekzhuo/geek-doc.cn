# Verilator 可复现构建：构建目录绝对路径是怎样泄漏进产物的，又在哪一层修掉（reproducible-verilator-build-path-prefix）

**对应教程**：<https://geek-doc.cn/eda/flow-reproducible-verilator-build-path-prefix.html>

同一份 RTL 与 C++ 仿真程序，在两个不同的绝对目录里各构建一次，比较生成文件与最终 ELF 的哈希，回答两个问题：构建目录的绝对路径会从哪里泄漏进产物？为什么单靠编译器的路径映射参数修不干净？

## 两条相互独立的泄漏通道

实验用一个最小 Verilog 模块 `rtl/top.v` 和 Verilator C++ 仿真程序 `tb.cpp`，刻意同时保留两条路径来源：

- **Verilator 烘焙的 Verilog 源文件名字面量**：Verilator 把传给它的源文件路径作为普通字符串常量写进生成模型（编译进 `Vtop__ALL.o`），用于行号与断言信息。它不是 `__FILE__` 宏，编译器的路径映射管不到它。
- **C++ 侧的 `__FILE__` 宏**：`tb.cpp` 里保留了一个 `__FILE__` 字符串，预处理期展开成编译命令里的源文件路径，这一条受 `-ffile-prefix-map` 控制。

## 四轮对照（每轮在两个不同绝对目录 A/B 各构建一次）

| 轮次 | 调用方式 | ELF 哈希 | Verilog 字面量泄漏 | C++ `__FILE__` 泄漏 |
|---|---|---|---|---|
| R1 朴素 | 绝对路径调用 Verilator | A/B 不同 | 有 | 有 |
| R2 相对路径 | `cd` 进工程后用相对路径 | A/B 字节相同 | 无 | 无 |
| R3 绝对路径 + `-ffile-prefix-map` | 仅加编译器路径映射 | A/B 仍不同 | **仍有** | 无（被映射掉） |
| R4 相对路径 + `-g` + 路径映射 | 调试构建 | A/B 字节相同 | 无 | 无，DWARF `DW_AT_comp_dir` 归一为 `SRC/obj_dir` |

R3 是关键反例：`-ffile-prefix-map` 把 C++ 通道修干净了，却碰不到 Verilator 烘焙的 Verilog 字面量，ELF 仍然不可复现。要让产物与构建目录解耦，Verilator 调用层就得改传相对路径；编译器路径映射负责的是 C++/DWARF 那一层，两者各管一段。

## 复现

```bash
docker run --rm -v "$PWD":/work -w /work geek-eda:ccache bash verify.sh
```

`verify.sh` 会把整套实验复制到临时目录重跑（不覆盖仓库里的 `matrix.tsv` 快照），对四轮的 ELF 一致性、两类泄漏计数、元数据文件、DWARF 归一化和 smoke 输出做 23 项断言，最后打印 `VERIFY ALL-OK`。

宿主机直接装了 Verilator 5.020 与 g++ 时也可以：

```bash
make run      # 跑四轮并刷新 matrix.tsv
make verify   # 独立断言
```

## 产物与稳定量

`matrix.tsv` 里 ELF 一致性（`elf_match`）、各类泄漏计数、元数据文件数、DWARF 标记和 smoke 结果是跨运行稳定的契约量；R1/R3 的哈希前缀会随每次的临时目录名变化（绝对路径被烘焙进去了，这本身就是要展示的现象），R2/R4 因为路径已归一，哈希前缀跨运行保持不变。构建全部在容器原生 overlayfs 的 `mktemp` 目录中进行，不依赖宿主共享挂载的权限语义。
