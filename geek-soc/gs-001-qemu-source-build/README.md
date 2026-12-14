# GS-001 固定版本 QEMU 源码构建实验

**对应教程**：https://geek-doc.cn/soc-qemu/geek-soc-qemu-source-build-dev-env.html （上线后生效）

geek-soc 工程 M0 里程碑的第一个实验：在干净目录里从源码可重复地构建一个版本固定的 QEMU（11.1.2），只打开 `riscv64-softmmu` 一个目标，作为后续自研 `geek_soc64` 机器补丁系列的基线。

## 固定版本与完整性

- 源码包：`qemu-11.1.2.tar.xz`，来自 <https://download.qemu.org/qemu-11.1.2.tar.xz>
- SHA-256：`731b5681e4bb18be313231579b8efd0296c5b015fa36dc533874b639ba838016`
- 该哈希与 Homebrew homebrew-core 中 qemu 11.1.2 formula 公布的值一致，可交叉核对

## 复现方式

```bash
bash build.sh          # 默认在脚本目录下建 work/ 工作区
# 或指定已有工作区（复用已下载的源码包）：
bash build.sh ~/Project/geek-soc/work
```

脚本依次完成：环境快照 → 下载（可选）并校验 SHA-256 → 删除旧树后干净解包 → 源码外 `configure`（`--target-list=riscv64-softmmu --disable-docs --disable-werror`）→ `ninja` 并行构建 → `qemu-system-riscv64 --version` 与固定版本号对拍。构建成功最后打印 `===== GS-001 BUILD OK =====`。

## 宿主依赖

macOS 上通过 Homebrew 提供：`clang`、`meson`、`ninja`、`pkg-config`、`glib`、`pixman`。Linux 发行版对应安装 `build-essential`、`meson`、`ninja-build`、`pkg-config`、`libglib2.0-dev`、`libpixman-1-dev` 即可，脚本本身不区分平台（并行度自动取 `sysctl hw.ncpu` 或 `nproc`）。

## 目录说明

- `build.sh`：一键构建脚本，版本号与预期哈希写死在文件头
- `run1.log`：一次完整真实构建的原始输出（环境快照、校验、configure、ninja、版本对拍）
