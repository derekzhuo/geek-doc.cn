# XO-001：xv6 实验环境与第一次 shell

**对应教程**：https://geek-doc.cn/xv6/beginner/xv6-lab-env-docker-setup.html

这个目录提供一条可重复的 xv6-riscv 启动流程：检查固定版本、把 `/opt/xv6` 复制到 `/work/xv6`、清理旧产物、编译、启动 QEMU，等待 shell 就绪后执行 `ls` 和 `exit`，最后退出 QEMU。

## 前提

- Docker 可用；本次验证环境为 Docker 24.0.7，宿主机为 macOS x86_64。
- 宿主机有 Python 3，且运行脚本的系统支持 Unix PTY 与 `termios`；脚本不依赖第三方 Python 包。
- 本地已有 `geek-eda:xv6`，其中 `/opt/xv6` 对应上游 commit `fa2ddcb7ca87a77af579380a6eafd5aff163b44f`，并包含 `/opt/eda-golden-xv6.lock`。
- 也可以使用等价镜像，通过 `IMAGE` 指定；镜像需要提供 RISC-V 交叉编译器、QEMU、make，以及上述固定版本源码和 lock 文件。

本篇镜像的实测平台是 `linux/amd64`，QEMU 为 8.2.2，`riscv64-unknown-elf-gcc` 为 13.2.0。

## 运行

```bash
./run.sh
```

默认使用 Docker 命名卷 `xv6-work`。容器删除后，卷中的 `/work/xv6` 仍然保留；再次运行会复用这份可写源码，但每次都会执行 `make clean` 后重新编译，确保编译器确实参与构建。

可以通过环境变量覆盖镜像、卷名和容器名：

```bash
IMAGE=geek-eda:xv6 VOLUME=xv6-work ./run.sh
```

只想在已有构建产物上启动 QEMU：

```bash
./qemu_session.py --skip-clean --output results/qemu-session.log
```

脚本等待 `init: starting sh` 和 `$ ` 后才发送 `ls`，看到 `README` 和下一个提示符后发送 `exit`，随后向 QEMU 发送 `Ctrl-A X`。不要在 QEMU 刚启动时立即灌入命令；xv6 初始化串口前发送的字符可能丢失。

## `exit` 的实际行为

这个基线没有独立的 `exit` 用户程序。实测在 xv6 shell 中输入 `exit` 会得到：

```text
$ exit
exec exit failed
$ QEMU: Terminated
```

其中 `QEMU: Terminated` 来自随后发送的 `Ctrl-A X`，不是 `exit` 命令触发的关机。shell 仍在运行时，按 `Ctrl-A`，松开后再按 `X` 即可退出 QEMU。

## 结果文件

- `results/environment.log`：宿主机、Docker、镜像平台、lock 和工具版本。
- `results/eda-golden-xv6.lock`：镜像内的版本记录。
- `results/qemu-session.log`：干净编译、QEMU 启动、`ls`、`exit` 和正常退出的完整记录。
- `results/error-no-source.log`：空 `/work` 中执行 make 的报错。
- `results/error-toolchain-path.log`：交叉编译器不在 `PATH` 时的报错。

仓库只保存脚本和文本记录，不保存 xv6 源码、`fs.img`、`kernel`、目标文件或其他编译产物。
