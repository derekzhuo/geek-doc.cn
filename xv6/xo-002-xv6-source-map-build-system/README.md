# XO-002：xv6 源码地图与增量构建

**对应教程**：https://geek-doc.cn/xv6/beginner/xv6-source-map-build-system.html

这个目录记录 xv6-riscv 固定版本的构建依赖实验：清理后执行普通 `make`，再执行 `make fs.img`，观察无改动时的增量结果；分别触碰内核源文件 `kernel/console.c` 和用户源文件 `user/ls.c`，比较内核链接、用户程序链接和 `fs.img` 重新打包的范围。

## 前提

- Docker 可用，本地已有 `geek-eda:xv6`。
- 镜像中的 `/opt/xv6` 对应 xv6 commit `fa2ddcb7ca87a77af579380a6eafd5aff163b44f`，并提供 GNU Make、RISC-V 交叉编译器和 QEMU。
- 脚本会新建一次性容器，把 `/opt/xv6` 复制到容器内的 `/work/xo002-src`。它不修改 `/opt/xv6`，也不使用命名卷或其他人的容器。

实测环境为 Ubuntu 24.04.5 容器用户态、GNU Make 4.3、`riscv64-unknown-elf-gcc` 13.2.0、QEMU 8.2.2。本实验只构建和检查产物，不启动 QEMU。

## 运行

```bash
chmod +x run.sh experiment.sh
./run.sh
```

可用环境变量覆盖镜像或容器名：

```bash
IMAGE=geek-eda:xv6 CONTAINER=my-xv6-build ./run.sh
```

默认在结束时删除本次创建的容器。需要保留容器内的源码和产物以便继续检查时：

```bash
KEEP_CONTAINER=1 CONTAINER=my-xv6-build ./run.sh
```

然后可用 `docker exec -it my-xv6-build bash` 进入容器，工作副本位于 `/work/xo002-src`。检查完毕后自行删除该容器。

## 观察点

- 该基线的第一个 Makefile 目标是 `kernel/kernel`，所以无参数 `make` 只检查内核及其依赖，不会仅凭 `UPROGS` 构建全部用户程序。
- `make fs.img` 会构建 `mkfs/mkfs`、`UPROGS` 中列出的用户程序，并把它们和 `README` 打包为 `fs.img`。
- `kernel/console.c` 的时间戳变新后，普通 `make` 重新编译 `console.o`、链接 `kernel/kernel`，并重新生成反汇编与符号文件；`fs.img` 不属于这条依赖链。
- `user/ls.c` 的时间戳变新后，普通 `make` 仍只报告内核无需更新；执行 `make fs.img` 才会重编 `ls.o`、重链 `user/_ls` 并重新生成磁盘镜像。
- 编译器的 `-MD` 参数生成 `.d` 文件，顶层 Makefile 通过 `-include kernel/*.d user/*.d` 读入头文件依赖。

实验只用 `touch` 改变时间戳，不修改源码内容；结束前的 `git diff --exit-code` 应为 0。

## 结果文件

- `results/build-session.log`：环境版本、完整构建命令、产物信息、`.d` 内容节选和两次增量实验的原始输出。

仓库只保存脚本和文本记录，不保存 xv6 源码、目标文件、`kernel/kernel`、用户可执行文件或 `fs.img`。
