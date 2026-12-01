# ccache direct 与 preprocessor 模式对照实验（Verilator 生成头场景）

**对应教程**：https://geek-doc.cn/concepts/cpp-perf/ccache-direct-vs-preprocessor-verilator.html （上线后生效）

用一个多模块 Verilator 模型（ALU、寄存器堆、FIFO、控制 FSM 四个子模块）制造
大量生成 C++ 翻译单元，再经 `ccache g++` 编译，对照 ccache 两种命中模式在四种
改动情形下的真实行为：

- direct 模式（`CCACHE_DIRECT=true`）：先查 manifest，命中则连预处理都跳过；
- preprocessor 模式（`CCACHE_NODIRECT=true`）：每次先跑预处理，按预处理结果查重。

四种情形：①冷缓存 ②无改动重建 ③只改生成头注释 ④改生成头内容（`GEN_STEP` 7→13）。

## 目录

```
rtl/                   四个 SystemVerilog 子模块 + top
cpp/tb_main.cpp        C++ 驱动，2000 拍激励并折叠出 64 位 checksum
cpp/checker.cpp        第二个包含生成头的翻译单元
tools/gen_header.sh    生成 gen/gen_params.h（base/comment/content 三种形态）
tools/debug-attribution.sh  全新缓存下四种 direct 决策的 CCACHE_DEBUG 归因
Makefile               verilate 一次，16 个翻译单元全部经 ccache g++ 编译
run.sh                 四情形 × 两模式完整矩阵 + 三轮计时 + 正确性核对
results/               实测日志（ccache -s、计时、debug 归因、checksum 核对）
```

## 复现

环境要求 Docker（镜像 `geek-eda:ccache`，内含 Verilator 5.020、ccache 4.9.1、
g++ 13.3）；本机直接跑则需要同等版本工具链。

```bash
docker run --rm -v "$PWD":/work -w /work geek-eda:ccache bash run.sh
```

产物说明：`obj_dir/` 为 Verilator 生成代码，`build/` 为对象与可执行文件，
`.ccache-*/` 为两种模式各自的缓存，均在 `.gitignore` 中，不入库。

## 预期结果（2026-12-02，容器内实测）

每次构建 16 个可缓存翻译单元（另加 1 次不可缓存的链接调用）：

| 情形 | direct 模式 | preprocessor 模式 |
|---|---|---|
| 冷缓存 | 16 miss，约 22.7 s | 16 miss，约 22.5 s |
| 无改动重建 | 16 direct hit，约 0.56 s | 16 preprocessed hit，约 5.9 s |
| 只改注释 | 14 direct + 2 preprocessed hit，约 1.0 s | 16 preprocessed hit，约 5.9 s |
| 改头内容 | 14 direct hit + 2 miss，约 1.9 s | 14 preprocessed hit + 2 miss，约 6.8 s |

两种模式在每种情形下 smoke 测试 checksum 完全一致（见
`results/correctness-check.log`）；改头内容后 checksum 变为
`0xc82970d0dc616aba`，其余三种情形保持 `0xc8296edfb8c38132`。
