**对应教程**：<https://geek-doc.cn/crash/verilator-dpi-asan-use-after-free.html>（文章上线后生效）

# Verilator DPI ASan use-after-free 对照实验

同一份 SystemVerilog 向量依次执行：创建 transaction、第一次回调、释放 owner、第二次回调。缺陷版的回调登记项保留已释放对象的裸指针；修复版用 `std::shared_ptr` 让 owner 与回调登记项分别持有引用，owner 释放后回调仍可安全读取。第三个构建是不插桩的缺陷版，用来观察“没有当场崩溃”不等于生命周期正确，不承诺它一定正常运行。

## 依赖

- Linux x86-64
- Verilator、GNU make、g++，以及 g++ 对应的 AddressSanitizer 运行时
- 本次环境：Ubuntu 24.04.5 LTS、Verilator 5.020（Debian 5.020-1）、g++ 13.3.0（Ubuntu 13.3.0-6ubuntu2~24.04.2）、GNU Make 4.3

全新 Ubuntu 24.04 容器可执行：

```bash
docker run --rm --platform linux/amd64 -v "$PWD:/work" -w /work ubuntu:24.04 \
  bash -c 'apt-get update && DEBIAN_FRONTEND=noninteractive apt-get install -y --no-install-recommends verilator g++ make && make verify'
```

已有依赖时直接运行：

```bash
make verify
```

`make verify` 会分别构建 `build/buggy`、`build/fixed` 和 `build/plain`，保存并检查三份运行日志。ASan 运行参数固定为：

```bash
ASAN_OPTIONS=detect_leaks=0:abort_on_error=0:exitcode=86
```

`exitcode=86` 只用于让验证脚本稳定区分“命中 ASan 预期错误”和其他退出状态，不是 Unix 信号编号。`detect_leaks=0` 让这个只关注非法访问的最小实验不被进程退出时的全局指针生命周期干扰。

## 单独复现

```bash
make buggy fixed plain

mkdir -p run
cd run
ASAN_OPTIONS=detect_leaks=0:abort_on_error=0:exitcode=86 \
  ../build/buggy/Vtop > ../results/buggy-asan.log 2>&1
echo "$?"   # 86

ASAN_OPTIONS=detect_leaks=0:abort_on_error=0:exitcode=86 \
  ../build/fixed/Vtop > ../results/fixed-asan.log 2>&1
echo "$?"   # 0

../build/plain/Vtop
```

最终一轮干净重建的 28 项断言全部通过：缺陷版退出 86，修复版退出 0。未插桩对照在该轮没有发生段错误，但第二次回调读到已变化的数据，校验失败后以 2 退出；其他编译器或堆布局下也可能表面正常或异常退出。

缺陷版报告必须包含：

- `heap-use-after-free` 与 `READ of size 4`；
- `callback_dispatch` 的访问栈和生成的 DPI wrapper；
- `transaction_release` 的 `freed by` 栈；
- `transaction_create` 的 `previously allocated by` 栈。

修复版必须完成 `cycle=7` 与 `cycle=9` 两次回调，两次都读到 `tx_id=41 payload=112`，随后打印 `FIXED_VECTOR_PASS dispatches=2 failures=0`。验证脚本不仅检查进程退出码，还分别抽取访问、释放和分配栈并匹配关键源码帧。

## 结果目录

- `results/buggy-asan.log`：完整 ASan 报告与固定退出码；
- `results/fixed-asan.log`：修复后同一向量的完整通过记录；
- `results/plain-uninstrumented.log`：未插桩缺陷版的实际表现；
- `results/buggy-access-stack.txt`、`buggy-freed-stack.txt`、`buggy-allocated-stack.txt`：从报告中抽出的三段栈；
- `results/verify.log`：环境、全部断言和最终汇总。

未插桩构建属于未定义行为，结果会随编译器、glibc、堆布局和后续分配变化。脚本记录它的实际退出码和输出，但不把“表面正常”当成可移植结论，也不要求它必然发生段错误。

`make clean` 删除 `build/` 与 `run/`，保留 `results/`。不要把可执行文件、对象文件或 core 提交到代码仓库。
