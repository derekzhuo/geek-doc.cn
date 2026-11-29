# Icarus Verilog command file 相对路径复现实验

**对应教程**：https://geek-doc.cn/eda/flow-iverilog-command-file-relative-paths.html（教程上线后生效）

这份工程只改变调用 `iverilog` 时的工作目录，RTL、testbench 与相对路径 command file 始终不变。随后生成含绝对源码路径的 command file，在相同三个目录复跑。

## 目录

- `demo/rtl/path_probe.v`：被编译的组合逻辑。
- `demo/tb/tb_path_probe.v`：自校验 testbench。
- `demo/config/relative.f`：按实验根目录书写的相对源码路径。
- `demo/outside/`：独立于 command file 目录的外部调用目录。
- `run.sh`：执行八次编译，核对预期成功或失败，并打印每一步退出码。
- `results/run1.log`：Icarus Verilog 13.0 的一次完整运行记录。

## 复现

需要 Bash、Make 和 Icarus Verilog。进入本目录后执行：

```bash
make run
```

脚本不修改 RTL 或 `relative.f`。它在 `build/absolute.f` 生成绝对路径清单，所有编译产物也位于 `build/`。若八次结果都符合预期，脚本退出码为 0；这里的 0 表示对照关系成立，不代表八条编译命令都成功。四个负例除检查非零退出外，还断言第一段非空诊断包含 `demo/rtl/path_probe.v: No such file or directory`，无关错误会使整体验证失败。

输出中的 `$ROOT` 是脚本在写日志时对本实验根目录做的稳定占位；编译和运行仍使用真实绝对路径。这样记录不包含特定机器的用户目录，同时保留可对照的错误位置与退出码。


单独从某个目录观察行为时，把 `<experiment>` 换成本目录的绝对路径：

```bash
cd <experiment>
iverilog -g2012 -s tb_path_probe -o build/root.vvp -f demo/config/relative.f

cd <experiment>/demo/config
iverilog -g2012 -s tb_path_probe -o <experiment>/build/config.vvp -f relative.f

cd <experiment>/demo/outside
iverilog -g2012 -s tb_path_probe -o <experiment>/build/outside.vvp -f ../config/relative.f
```

清理生成物：

```bash
make clean
```
