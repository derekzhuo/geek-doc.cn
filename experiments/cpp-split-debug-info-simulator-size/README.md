# C++ 分离调试信息实测：strip 后还能不能用 gdb 还原崩溃栈

**对应教程**：<https://geek-doc.cn/concepts/cpp-perf/cpp-split-debug-info-simulator-size.html>

用同一个多翻译单元仿真器工程（`main` → `TrafficModel::faulting_run` → `Datapath::push` → `MixCore::step`），固定同一份 `-O2 -g` 目标文件，只改变调试信息的发布形态，对照四种产物：

- **full**：`-g` 调试信息内嵌在可执行文件里；
- **split**：`objcopy --only-keep-debug` 抽出 `sim.debug`，主程序 `--strip-debug` 后用 `--add-gnu-debuglink` 写回指针；
- **stripped**：`strip --strip-all`，连符号表一并移除；
- **nog**：对象本身以 `-g0` 编译的参照组。

测量四件事：产物字节体积与 `text/data/bss` 段、带 `-g` 与 `-g0` 链接的峰值 RSS、200 万周期确定性负载的运行签名、同一次空指针崩溃在 gdb 里的三档回溯可读性。

## 依赖

- g++（支持 C++17）、GNU make、binutils（objcopy / readelf / nm / addr2line / strip）
- gdb 与 `/usr/bin/time`（Debian/Ubuntu 上分别是 `gdb` 与 `time` 包）
- 仓库提供的复现命令基于 Docker 镜像 `geek-eda:ccache`（Ubuntu 24.04 + g++ 13.3 + gdb 15.1），本机直接装上述工具亦可

## 复现

```bash
make            # 构建 full/split/stripped/nog 四种形态
make run        # 运行 200 万周期负载，对照四个签名
# 一键采集全部证据（体积、链接峰值 RSS、签名、三种 gdb 崩溃栈）
bash run.sh
```

不带 Docker 时直接 `bash run.sh` 即可，脚本只依赖上面列出的工具；`results/` 已附带 2026-12-05 在 g++ 13.3 / gdb 15.1 下的实测日志，可与本地输出直接比对。

## 实测结论（results/）

| 形态 | 文件字节 | `.debug_info` | text/data/bss | gdb 崩溃栈 |
|---|---:|---|---|---|
| full | 132416 | 有 | 5691 / 768 / 8 | 精确到 `model.cpp:13`，带参数值 |
| split 主程序 | 17416 | 无（经 `.gnu_debuglink` 关联） | 5691 / 768 / 8 | 与 full 逐字相同 |
| split 的 sim.debug | 121040 | 独立保存 | — | — |
| stripped | 14568 | 无 | 5691 / 768 / 8 | 仅地址 + `?? ()` |
| nog（-g0） | 17536 | 无 | 5691 / 768 / 8 | — |

四种形态运行签名同为 `1d48504b`；带 `-g` 与 `-g0` 的链接峰值 RSS 分别为 19116 KB 与 19164 KB，调试信息不增加链接期内存负担。结论：常规发布走「瘦主程序发版、`.debug` 按构建号归档」的分离路线，全 strip 仅适用于确无回溯需求的场景。

## 目录说明

- `src/`：仿真器源码（main / model / core 三个 TU + 共享头文件）
- `Makefile`：四形态构建目标
- `run.sh`：完整证据采集脚本，输出到 `results/`
- `show-evidence.sh`：把关键证据压缩到一屏的展示脚本
- `results/`：实测日志（体积、链接峰值、运行签名、gdb 回溯、addr2line 核对）
- `build/`、`*.o`、`*.debug` 为构建产物，已由 `.gitignore` 排除，`make clean` 可清理
