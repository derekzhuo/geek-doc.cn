# 回归构建：每 worker 私有构建 vs 一次构建共享只读产物（regression-compile-once-artifact-reuse）

**对应教程**：<https://geek-doc.cn/concepts/cpp-perf/regression-compile-once-artifact-reuse.html>

对照回归批处理里两种交付可执行文件的方式，回答「怎样避免重复编译，又不把运行参数烘进二进制」：

- **方案 A 私有构建**：每个 worker 各持一份源码、各自 `g++ -O2` 编译，再跑自己的 ELF。
- **方案 B 共享只读产物**：只编译一次，把 ELF 设为只读（555），多个 worker 并行执行同一个文件，运行参数（seed）通过命令行传入。

被测程序 `src/app.cpp` 用大量浅深度模板实例制造稳定的编译成本；seed 从 `argv` 读取，刻意不写进二进制，因此同一个 ELF 用不同 seed 会得到不同的确定性结果。

## 复现

```bash
docker run --rm -v "$PWD":/work -w /work geek-eda:ccache bash verify.sh
```

宿主机直接有 g++ 时也可：

```bash
make run      # 跑实验并落 run1.log
make verify   # 干净重跑并机械断言，末行打印 VERIFY ALL-OK
make matrix   # 把 matrix.tsv 渲染成 matrix.md
```

## 测量与断言

`verify.sh` 从干净 `work/` 重跑 `run.sh`，再逐条核对：

| 断言 | 含义 |
|---|---|
| 私有构建编译 4 次、共享构建编译 1 次 | 重复编译被消除（核心指标） |
| 私有累计编译耗时 ≥ 共享的 2 倍 | 时间只作佐证，阈值留裕量吸收调度抖动 |
| 四个不同 seed 得到四个不同输出 | seed 在运行期生效 |
| ELF 内 `strings` 命中 seed 字面量为 0 | 参数没有烘进二进制 |
| 私有与共享在相同 seed 下输出完全一致 | 复用产物不改变结果 |
| 并行执行前/中/后 sha256 完全一致 | 并发读不损坏共享产物 |
| 共享 ELF 权限为 555 | 只读，防 worker 误改 |

通过判据：末行打印 `VERIFY ALL-OK`、退出码 0。实测编译毫秒数随机器负载波动，文章与图只引用当次 `matrix.tsv` 的真实读数，不写死固定倍数。
