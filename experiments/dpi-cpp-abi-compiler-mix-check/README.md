# DPI-C C++ ABI 混编加载前检查实验（dpi-cpp-abi-compiler-mix-check）

**对应教程**：https://geek-doc.cn/eda/flow-dpi-cpp-abi-compiler-mix-check.html （上线后生效）

DPI 风格的共享库对外只暴露 `extern "C"` 接口，但如果接口签名里夹带 `std::string`
这类 C++ 标准库类型，换一套编译选项后会发生什么？本实验在纯 GCC 工具链下用
`_GLIBCXX_USE_CXX11_ABI=0/1` 制造真实的双 ABI 组合，记录链接期与运行期的实际症状，
再用 `nm -C`、构建清单和一份加载前预检脚本演示怎样在运行前拦住不匹配；同时给出
只传 POD 结构与不透明句柄的正确边界，以及一个头文件布局漂移（旧对象配新头）的对照实验。

## 目录结构

```text
src/abi_probe.cpp          打印当前 TU 的 _GLIBCXX_USE_CXX11_ABI 与编译器版本
src/bad/                   坏例：extern "C" 边界传 const std::string&
  dpi_bad.h                边界头文件（含 C++ 语言链接的对照函数）
  bad_model.cpp            编成 libbad_a0.so / libbad_a1.so 两个 ABI 版本
  bad_main.cpp             仿真主程序
  named_main.cpp          调用 C++ 语言链接对照函数，用于链接期失败对照
src/good/                  好例：POD 结构 + 不透明句柄 + const char* 带长度
  dpi_good.h
  good_model.cpp           编成 libgood_a0.so / libgood_a1.so
  good_main.cpp
src/layout/                布局漂移例：Packet 头文件 v1/v2，旧生产者对象配新消费者
  packet_layout.h
  producer.cpp
  consumer.cpp
run.sh                     构建全部组合并把证据写入 results/
preflight.sh               加载前预检清单（退出码 0 通过 / 3 拦截）
verify.sh                  隔离临时目录重跑并执行 34 项确定性断言
results/                   一次真实运行的完整日志快照
```

## 实验覆盖什么

- **坏例 B0/B2**：库与主程序 ABI 取值相同（都为 1 或都为 0），链接、运行均正常。
- **坏例 B1**：库以 `-D_GLIBCXX_USE_CXX11_ABI=0` 编译、主程序取默认值 1。
  `extern "C"` 压掉了名字改编，链接期没有任何报错；运行期不崩溃，却出现静默语义
  损坏：库里读出的字符串长度为 0，而字符数据仍可打印。
- **链接期对照 B3**：同样的 ABI 组合换成 C++ 语言链接函数，改编名里的 ABI 标签对不上，
  链接直接报 `undefined reference`，证明问题本来可以在链接期被发现。
- **符号证据**：`nm -D -C` 下新 ABI 库显示 `std::__cxx11::basic_string<...>`，
  旧 ABI 库显示 `std::string const&`；原始符号里旧 ABI 是 `RKSs` 标签。
- **好例 G1-G4**：库与主程序四种 ABI 组合全部链接通过、退出码为 0，业务输出逐字节一致，
  且好库导出符号中 STL 类型名计数为 0。
- **布局漂移**：v1 头（`sizeof(Packet)=8`）编译的生产者对象不重编，直接与 v2 头
  （`sizeof=12`）编译的消费者链接，消费者把旧 `len` 字段读成 `flags`、新 `len`
  位置读到堆上垃圾值；构建清单记录每个 TU 的头版本与 sizeof，预检脚本据此拦截。
- **预检阴性对照**：预检对坏例边界与漂移清单返回退出码 3（BLOCK），对好例边界与
  全量重编后的干净清单返回 0（PASS）。

## 运行方式

```bash
make run      # 构建全部组合，证据写入 results/
make verify   # 隔离临时目录重跑，末尾应输出 checks pass=34 fail=0 / VERIFY ALL-OK
```

参考环境：Ubuntu 24.04 容器，g++ 13.3.0、GNU binutils 2.42、glibc 2.39，仅使用 GCC
工具链与 binutils，不依赖 cmake。容器化一条命令：

```bash
docker run --rm -v "$PWD":/work -w /work geek-eda:ccache \
  bash experiments/dpi-cpp-abi-compiler-mix-check/verify.sh
```

## 边界与纪律

- 本实验不测量任何耗时，断言只针对退出码、符号名与输出内容等确定性事实。
- B1 的症状是本环境（g++ 13.3、libstdc++ 随 Ubuntu 24.04）下的真实记录，不同版本
  标准库的内部布局不同，可能表现为崩溃或其他异常，不能把本次症状外推成普遍规律。
- 实验环境不含 Clang；GCC/Clang 混编属于同类 ABI 风险，判据同样是边界只传 POD、
  用 `nm -C` 与构建清单核对，但本仓不提供 Clang 实测输出。
