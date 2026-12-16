# 回归产物 gzip / zstd 压缩对照

**对应教程**：https://geek-doc.cn/tools/disk/zstd-gzip-regression-artifact-compression.html （文章上线后生效）

这个实验比较固定回归日志、简化二进制波形记录和已经压缩的数据流，回答三个实际问题：

- 不同压缩等级能省多少字节，压缩 CPU 与解压 CPU 分别是多少；
- 更高等级是否一定更小，解压成本是否随压缩等级显著增加；
- 对 gzip/zstd 内层归档再次压缩，是否值得，以及截断的压缩流能否被发现。

所有输入均由 `scripts/generate_samples.py` 确定性生成。二进制文件是带 24 字节记录的简化 trace，不是 VCD、FST 或商业波形格式；结论不能直接套到这些格式上。

## 环境与工具

正式结果采集于 2026-12-17（北京时间）：

- MacBookPro16,1，macOS 26.5.2，x86_64，12 个逻辑 CPU，16 GiB 内存；
- Apple gzip 479；
- zstd CLI 1.5.7，单线程 `-T1`；
- Python 3.15.2。

测量没有 CPU 亲和性绑定或宿主机隔离。每个 case 正式计时前先做一次压缩和解压预热，因此属于暖页缓存；没有执行 `fsync`，不代表冷缓存或物理磁盘写入性能。墙钟包含进程启动、读取和输出写入，CPU 为子进程 user/sys 时间之和，压缩后的 SHA-256 计算不在计时区间内。

## 固定输入

默认生成 65,536 行文本日志和 524,288 条二进制记录。完整重新生成后，三个文件的字节数和 SHA-256 与下表一致。

| 分组 | 文件 | 字节 | SHA-256 |
|---|---|---:|---|
| repetitive-text | repetitive.log | 10,289,152 | `ec34c5481ef03969194f09c8d91a3da6f410b2cd04fab946ee0dd96cb12d4ea1` |
| irregular-text | irregular.log | 10,920,085 | `e134f4037914a994114e9fec1c9e9731f1df9dcdef9dd0d9a82c7dcbe92c7e68` |
| binary-trace | trace.gdbin | 12,582,936 | `37b1f9b04d7bf2246f966f4daafaa6a2422c1a790f984271ec167a37fc219012` |

二次压缩的内层文件都来自 `irregular-text`：

| 分组 | 内层配置 | 字节 | SHA-256 |
|---|---|---:|---|
| already-gzip | gzip -6 | 2,503,743 | `ad7d1248f0c05926dc8c834495385f2334b497783f189405512e157af593c791` |
| already-zstd | zstd -3 | 2,677,286 | `398bd3a488d985c56b45f83df44e7455e0a13d7062c873db2d634e1cd67b04b4` |

## 复现

需要 Python 3.10+、支持 `-n` 和 `-c` 的 gzip、支持 `-T1` 的 zstd，以及 Unix 的 `resource.getrusage`；不需要安装 Python 第三方包。

```bash
make test
bash run.sh results/reproduced 5 3
bash verify.sh results/reproduced
```

`run.sh` 会在临时目录生成输入，完成：

1. 三组原始数据 × gzip `-1/-6/-9` 与 zstd `-1/-3/-19`，每组 5 轮；
2. 两个已压缩内层文件 × 外层 gzip `-6`、zstd `-3`，每组 3 轮；
3. 每轮解压后的 SHA-256 比对；
4. 各截断末尾 4,096 字节的 gzip/zstd 副本阴性测试；
5. 汇总 CSV 与一致性检查。

原始输入、压缩包和解压输出在临时目录中创建并删除，不会写入结果目录。`run.sh` 拒绝覆盖已经含有 `runs.csv` 的目录；重新采集请使用新目录。`results/raw` 保存本次正式结果，复现请写入 `results/reproduced`。

不同 gzip 实现和版本可能产生不同的压缩字节数，因此跨机器复现时不应要求归档大小逐项相同；应核对原始输入哈希、解压哈希、测试退出码和同机趋势。

## 本次主要结果

下表为 5 轮中位数。完整逐轮墙钟、user/sys CPU、归档哈希和最小最大值见 `results/raw/runs.csv` 与 `results/raw/summary.csv`。

| 输入 | 配置 | 归档字节 | 节省比例 | 压缩 CPU ms | 解压 CPU ms |
|---|---|---:|---:|---:|---:|
| repetitive-text | gzip -6 | 842,967 | 91.81% | 75.0 | 10.0 |
| repetitive-text | zstd -3 | 257,502 | 97.50% | 23.1 | 12.6 |
| repetitive-text | zstd -19 | 127,919 | 98.76% | 10,025.2 | 19.1 |
| irregular-text | gzip -6 | 2,503,743 | 77.07% | 235.8 | 22.1 |
| irregular-text | zstd -1 | 2,400,633 | 78.02% | 39.7 | 19.8 |
| irregular-text | zstd -19 | 1,940,134 | 82.23% | 6,846.4 | 25.5 |
| binary-trace | gzip -6 | 4,961,056 | 60.57% | 586.6 | 23.1 |
| binary-trace | zstd -3 | 3,839,077 | 69.49% | 73.4 | 21.4 |
| binary-trace | zstd -19 | 4,040,339 | 67.89% | 5,042.0 | 29.9 |

实验中出现了非单调结果：repetitive-text 的 gzip -9 比 gzip -6 大约 7.4 KiB；irregular-text 的 zstd -3 比 zstd -1 大约 270 KiB；binary-trace 的 zstd -19 比 zstd -3 大约 196 KiB。压缩等级会改变匹配和解析策略，不保证每一级都比前一级更小。

二次压缩的 3 轮中位数如下，`delta` 是外层归档相对内层文件的字节变化：

| 内层 | 外层 | 外层字节 | delta |
|---|---|---:|---:|
| already-gzip | gzip -6 | 2,504,526 | +783 |
| already-gzip | zstd -3 | 2,503,817 | +74 |
| already-zstd | gzip -6 | 2,678,124 | +838 |
| already-zstd | zstd -3 | 2,677,363 | +77 |

这些组没有获得空间收益，还额外消耗了压缩与解压 CPU。阴性对照中，两个截断流的 `test` 和解压命令退出码均为 1，部分输出小于原始明文文件且哈希不等于完整明文；原始内层归档在测试后保持不变。

## 文件说明

- `scripts/generate_samples.py`：确定性样本生成器与原始清单；
- `scripts/run_matrix.py`：预热、计时、逐轮哈希、二次压缩和截断测试；
- `scripts/verify_results.py`：结果行数、哈希、中位数、汇总和阴性对照检查；
- `scripts/test_generator.py`：小规模重复生成一致性测试；
- `results/raw/raw-manifest.json`：正式输入参数、字节数和 SHA-256；
- `results/raw/runs.csv`：102 条逐轮测量，其中主矩阵 90 条、二次压缩 12 条；
- `results/raw/summary.csv`、`summary.txt`：中位数与范围；
- `results/raw/negative-controls.csv`：截断流退出码、部分输出大小和哈希；
- `results/raw/environment.json`、`environment.txt`：工具版本和测量边界；
- `results/raw/matrix.log`：正式采集当时的终端转录，去掉了含调用路径的首行，保留首次 871 项检查的现场输出；
- `results/raw/verify.log`：事后用加强后的阴性对照检查对 `results/raw` 重跑 `verify.sh` 的完整输出，共 875 项检查及关键数值。

这些数字只描述本次文件集和环境，不是所有日志、波形或归档格式的固定压缩倍率。
