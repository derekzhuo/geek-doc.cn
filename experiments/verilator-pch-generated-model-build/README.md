# Verilator 多翻译单元工程的预编译头（PCH）收益实验

**对应教程**：https://geek-doc.cn/concepts/cpp-perf/verilator-pch-generated-model-build.html （上线后生效）

固定一个 Verilator 多翻译单元工程（4 个 RTL 模块生成模型 + 6 个 DPI 翻译单元 +
2 个用户翻译单元，所有翻译单元共享同一份公共头 `dpi/sim_pch.hh`），对照
`PCH=off`（每个 TU 常规解析公共头）与 `PCH=on`（公共头预编译为 `.gch` 并
`-include` 强制引入）两种配置，在干净构建、改单个 RTL、改单个 DPI 源三类场景下
各重复测量，量化预编译头的真实收益边界，并验证它与 ccache 同时开启时的交互。

## 目录

- `rtl/`：4 个可综合模块（alu/ctrl/fifo/regfile）与顶层 `top.sv`，实验期间不改 RTL 语义
- `dpi/`：6 个 DPI 翻译单元与公共头 `sim_pch.hh`（PCH 的预编译对象）
- `cpp/`：测试台 `tb_main.cpp` 与独立 checker（不 include 生成模型头，用于验证增量构建边界）
- `Makefile`：`PCH=on|off` 切换预编译头，`USE_CCACHE=1` 切换 ccache 包装
- `run.sh`：完整测量流水线（PCH smoke、2×3 矩阵各 5 轮、`-H` 证据、ccache 四配置交互、单 TU 探针、中位数汇总）
- `verify.sh`：确定性断言（重编集合、`.gch` 命中标记、ccache 计数器、功能签名），不墙钟断言
- `results/`：全部原始日志与 `summary.tsv` 中位数汇总

## 复现

```bash
# 宿主机入口（自动复制进容器原生文件系统，规避 bind mount IO 噪声）
bash run-in-docker.sh

# 容器内手动执行（geek-eda:ccache，Verilator 5.020 / g++ 13.3 / ccache 4.9.1 / 12 核）
docker run --rm -v "$PWD":/work -w /work geek-eda:ccache bash run.sh
docker run --rm -v "$PWD":/work -w /work geek-eda:ccache bash verify.sh

# 单场景手动验证
docker run --rm -v "$PWD":/work -w /work geek-eda:ccache make PCH=on verilate
docker run --rm -v "$PWD":/work -w /work geek-eda:ccache make PCH=on smoke
```

所有构建形态的 smoke checksum 必须相同；`verify.sh` 末尾输出
`VERIFY ALL-OK` 才表示断言全部通过。构建产物与 ccache 状态由 `.gitignore`
排除，`make distclean` 可完全清理。
