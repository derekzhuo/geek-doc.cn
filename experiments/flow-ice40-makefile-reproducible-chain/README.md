# iCE40 Makefile 可复现流程实验

**对应教程**：https://geek-doc.cn/chip-design/beginner/flow-ice40-makefile-reproducible-chain.html（教程上线后生效）。

这个最小工程把 24 位计数器从 Verilog 构建为 iCE40HX1K 比特流，并自动验证三件事：完整链能产出 JSON、ASC、BIN；输入不变时第二次 `make` 不调用任何工具；`make clean` 后重建的三个产物与首次构建逐字节一致。

## 一键运行

准备 Docker，在本目录执行：

```bash
bash run.sh
```

脚本先从本目录的 `Dockerfile` 构建 `ice40-makefile-reproducible:local`，再启动容器执行三组实验，不要求预载任何私有或本地已有镜像。需要强制重新下载基座信息并安装软件包、完全不使用 Docker 层缓存时执行：

```bash
bash run.sh --no-cache
```

也可以分开执行等价命令：

```bash
docker build --platform linux/amd64 --progress=plain -t ice40-makefile-reproducible:local .
docker run --rm --platform linux/amd64 \
  --mount "type=bind,src=${PWD},dst=/work" --workdir /work \
  ice40-makefile-reproducible:local bash ./verify.sh
```

Dockerfile 固定 Ubuntu 24.04 基座摘要，以及 make、Yosys、fpga-icestorm、nextpnr-ice40 四个直接安装包的完整版本。默认平台为 `linux/amd64`；其他 CPU 架构需要显式模拟或调整基座与软件包，不能把本记录的位级一致结论外推到未测试平台。构建需要访问 Ubuntu 软件源，离线环境要提前准备等价的软件包镜像或缓存；APT 源网络不可用时应让构建失败，而不是换用版本不明的宿主机工具。

镜像构建的完整 stdout、stderr 和退出状态写入 `results/image-build.log`。随后依次执行完整构建、无变化二次构建、clean 后重建，分别写入 `results/full-build.log`、`results/incremental.log`、`results/clean-rebuild.log`。任何命令或断言失败都会使脚本非零退出，只有全部检查通过才打印 `ALL_PASS`。

已有相同版本工具链的 Linux 环境也可以不使用 Docker，直接运行 `make ci`；这条路径只验证干净构建和产物存在性，不包含 Dockerfile 环境核验及三组哈希对账。

## 文件与依赖

- `Dockerfile`：固定基座摘要和四个直接依赖包版本，只安装本实验工具。
- `rtl/blink.v`：计数器 RTL。
- `constraints/blink.pcf`：iCE40HX1K TQ144 管脚约束，时钟、复位、LED 分别使用 21、62、99 脚。
- `toolchain.mk`：器件、封装、12 MHz 目标、布局种子 1 和工具名。
- `Makefile`：RTL→JSON→ASC→BIN 文件依赖，另含 `verify`、`versions`、`clean`、`ci` 目标。
- `verify.sh`：三组实验及哈希、时间戳、非空文件断言。
- `ci.yml`：push、pull_request、手动触发示例；CI 同样从 Dockerfile 构建环境，需要 Ubuntu 软件源网络。
- `results/`：真实镜像构建与运行记录、首次构建哈希基线。

构建目录和比特流等产物由 `.gitignore` 排除，执行 `make clean` 可全部删除。`.dockerignore` 避免把本地产物和历次日志送入镜像构建上下文。

## 本次结果

环境为 linux/amd64、Ubuntu 24.04.5 LTS，Yosys 0.33、nextpnr-ice40 0.6-3build5、fpga-icestorm 0~20230218gitd20a5e9-1、GNU Make 4.3。nextpnr 报告 28/1280 个 ICESTORM_LC、3/112 个 SB_IO、2/8 个 SB_GB，布线后时钟 Fmax 为 194.33 MHz，满足 12 MHz 目标。

三组实验均以状态 0 结束。第二次 `make` 报告 `Nothing to be done for 'all'`，三个文件的 SHA-256 与修改时间均未变化。clean 重建后 `sha256sum -c` 对三个文件均报告 `OK`；比特流 SHA-256 为：

```bash
ff7b08d93e26e9e683c75abba2ce4b91692242b386c7060afa3e383971fd4c89
```

该哈希结论只适用于本文固定环境和输入，不表示跨工具版本也能得到相同比特流。
