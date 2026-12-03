# Verilator output-split 分档与编译并行平衡实验

**对应教程**：https://geek-doc.cn/concepts/cpp-perf/verilator-output-split-compile-balance.html （上线后生效）

固定一个 128 个 worker 实例的参数化模型（`rtl/top.sv` + `rtl/worker.sv`），
用 Verilator `--output-split` 把同一份生成代码切成不同粒度的 C++ 翻译单元，
对照各档的干净构建耗时、单 TU 增量构建耗时、生成文件数、最大 TU 行数与仿真签名。

## 目录

- `rtl/`：worker 模块与 128 实例顶层（固定模型，扫档期间不改 RTL）
- `cpp/tb_main.cpp`：测试台，2000 拍激励后输出 64 位 checksum 与 last_out
- `Makefile`：`SPLIT=<行数>` 控制 `--output-split`，`J` 控制并行度
- `run.sh`：default / 4000 / 2000 / 1000 / 500 五档各三轮，产物在 `results/`

## 复现

```bash
# 容器内（geek-eda:ccache，Verilator 5.020 / g++ 13.3 / 12 核）
docker run --rm -v "$PWD":/work -w /work geek-eda:ccache bash run.sh

# 单档手动验证
docker run --rm -v "$PWD":/work -w /work geek-eda:ccache make SPLIT=1000
docker run --rm -v "$PWD":/work -w /work geek-eda:ccache make smoke
docker run --rm -v "$PWD":/work -w /work geek-eda:ccache make SPLIT=1000 incr
```

所有档位的 smoke checksum 必须相同；`results/checksum-uniq.log` 只应有一个值。
构建产物由 `.gitignore` 排除，`make distclean` 可完全清理。
