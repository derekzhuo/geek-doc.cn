# 回归产物去重：复制、内容哈希硬链接与只读内容仓的空间与别名风险（regression-artifact-dedup-hardlink-risks）

**对应教程**：<https://geek-doc.cn/tools/disk/regression-artifact-dedup-hardlink-risks.html>

回归平台会让大量 worker 产出内容相同的 ELF、波形与日志。这个实验用同一份 1 MiB 产物复制八份，对照三种落盘方式的 inode 与真实占用，并演示硬链接「一个 inode、多个名字」带来的原地改写风险与安全写法：

- **独立复制**：每个 worker 各 `cp` 一份，八个 inode，占八份空间，互不影响。
- **内容哈希硬链接**：按内容哈希存一份 canonical，再用 `ln` 给八个 worker 各建一个目录项，全部指向同一个 inode，数据块只存一份。
- **只读内容仓**：在硬链接基础上 `chmod -R a-w`，权限收紧到 444/555，从 DAC 层挡住原地改写。

## 复现

```bash
docker run --rm -v "$PWD":/work -w /work geek-eda:ccache bash verify.sh
```

宿主机自带 coreutils 与 bash 时也可 `make verify`。通过判据是末行打印 `VERIFY ALL-OK`、退出码 0。

## 关键结论（断言对应 matrix.tsv）

| 现象 | 实测 | 含义 |
|---|---|---|
| 独立复制唯一 inode 数 | 8 | 每 worker 一份，占用线性增长 |
| 硬链接/只读仓唯一 inode 数 | 1 | 八个别名共享一个 inode，链接数 9 |
| 真实块占用 | 复制 8,425,472 B vs 硬链接 1,089,536 B | 数据块按 8:1 去重（含目录开销后约 7.7 倍） |
| 可写硬链接树原地截断改写 | 8 个别名全部被污染、0 个幸免 | 改一个名字等于改全部别名 |
| 只读内容仓同样改写 | rc=1 Permission denied、0 污染 | DAC 权限位拒绝写入 |
| 临时文件 + 原子 rename | 仅 1 个别名换版本、7 个不变 | 换目录项不动旧 inode，是安全升级方式 |

## 重要的文件系统前提

实验工作区建在容器原生 overlayfs 临时目录（`mktemp -d`），只有 `matrix.tsv` 写回挂载目录。原因是 macOS 与容器之间的共享挂载（fakeowner/virtiofs）**不强制 Unix 权限位**：在共享卷上即便是 444 文件、以 `nobody` 身份也能写开，只读拒绝（rc=1）无法复现；原生文件系统上 `runuser -u nobody` 写 444 文件会正确得到 EACCES。硬链接 inode、链接数与 rename 换 inode 的语义在两种文件系统上一致，但权限结论只在真正实现 DAC 的文件系统（ext4/xfs/overlayfs 等）上成立。生产环境的 NFS、对象存储挂载、Windows 共享同样要先验证权限与硬链接语义，不能直接照搬。
