# 大规模激励文件读取：mmap 与 fread 的缺页、RSS 和吞吐对照（large-stimulus-mmap-read-vs-fread）

**对应教程**：<https://geek-doc.cn/concepts/storage/large-stimulus-mmap-read-vs-fread.html>

仿真器读取大型激励文件时，`mmap` 与 `fread` 的差别不只在调用接口。`mmap` 把文件页直接映射进进程地址空间，访问每个尚未建立页表项的页面都要走缺页异常；`fread` 通过内核把数据拷贝进用户态缓冲区，进程自身不为每个文件页建立 VMA 页表项。本实验用同一个确定性 64 字节记录文件，把两种读取方式放在相同缓存状态下对照。

## 实验设计

- 生成 128 MiB 固定内容文件，共 2,097,152 条 64 字节记录，校验和由记录序号、伪随机值和载荷字节共同计算。
- 全量扫描：顺序读取所有记录，比较冷缓存与热缓存。
- 稀疏跳过：每 64 条记录读取 1 条，即每个 4 KiB 页只碰一条记录，暴露非顺序访问时的行为差异。
- 冷缓存通过 `posix_fadvise(POSIX_FADV_DONTNEED)` 尽力丢弃页缓存；热缓存紧接同一后端的冷扫描运行。每次测量都是短生命周期进程，通过 `getrusage` 统计 minor/major fault，通过 `/proc/self/status` 的 `VmRSS` 计算驻留内存增量。

## 一次实测快照

毫秒耗时和吞吐随宿主机负载波动，只作量级参考；记录数、校验和、缺页方向、RSS 量级是稳定契约。

| 后端 | 模式 | 缓存 | 记录数 | 缺页（minor/major） | RSS 增量 | 吞吐 |
|---|---|---|---:|---:|---:|---:|
| mmap | 全量 | 冷 | 2,097,152 | 2050 / 1033 | 131,328 KiB | 1301.9 MiB/s |
| mmap | 全量 | 热 | 2,097,152 | 2051 / 0 | 131,328 KiB | 6086.8 MiB/s |
| fread | 全量 | 冷 | 2,097,152 | 3 / 0 | 256 KiB | 1241.1 MiB/s |
| fread | 全量 | 热 | 2,097,152 | 3 / 0 | 256 KiB | 1486.6 MiB/s |
| mmap | 稀疏 | 冷 | 32,768 | 2 / 32768 | 131,200 KiB | 0.753 MiB/s |
| mmap | 稀疏 | 热 | 32,768 | 2051 / 0 | 131,328 KiB | 423.6 MiB/s |
| fread | 稀疏 | 冷 | 32,768 | 3 / 0 | 256 KiB | 0.829 MiB/s |
| fread | 稀疏 | 热 | 32,768 | 3 / 0 | 256 KiB | 51.9 MiB/s |

同模式下两种后端的校验和完全一致：全量为 `cb1ecb70165131bd`，稀疏为 `98594ae5f0a6fab2`。热缓存下 `mmap` 仍有约两千次进程缺页，因为新进程要为映射重新建立页表项；它的 RSS 增量约 128 MiB，而 `fread` 始终保持约 256 KiB 用户缓冲。稀疏冷读时 `madvise(MADV_RANDOM)` 关闭顺序预读，32,768 个被触页分别产生 major fault，说明随机跳读会把 mmap 的页表成本暴露得最明显。

## 复现

```bash
docker run --rm -v "$PWD":/work -w /work geek-eda:ccache bash verify.sh
```

`verify.sh` 在临时目录重跑实验，不覆盖仓库中的 `matrix.tsv`。它校验 8 行测量、全量/稀疏记录数、四种后端组合的校验和一致、mmap 缺页与 RSS 显著高于 fread、吞吐为正数且 major fault 非负，共 33 项断言，最后打印 `VERIFY ALL-OK`。宿主机具备 g++ 与 Linux `/proc` 文件系统时，也可以执行 `make verify`。
