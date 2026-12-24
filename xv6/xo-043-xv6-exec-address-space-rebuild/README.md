# XO-043 xv6 exec 地址空间重建与失败回滚实测

固定提交 `fa2ddcb7ca87a77af579380a6eafd5aff163b44f`，镜像 `geek-eda:xv6`，`-smp 1` 串口会话。给 `kernel/exec.c` 的 `kexec()` 与 `kernel/sysfile.c:sys_exec` 挂 29 项只读计数（23 项累计 + 5 个 `last_*` + `cur_sz`）与 `SYS_execstat 34`，用十个坏 ELF 副本和两个栈边界参数拍 13 帧快照，对照「回滚只拆新表、提交才拆旧表」：

- `exec == ok + fail` 在 13 帧全部成立；`exec - call == 1 - path_fail - arg_fail`，多出的 1 次是 `forkret` 直接调用的 `kexec("/init")`；
- `namei` 失败走 `nofile` 不经 `bad:`；`short_hdr`、`bad_magic` 时 `pagetable` 仍为 0，`bad_pt_free` 不动；从 `memsz_lt`（F4）起每一帧 `bad_pt_free` 与 `bad_kept_old` 同步 +1，回滚释放的 6 次全为新表；
- 三道 program header 检查（`memsz_lt` / `overflow` / `unaligned`）之后是 `uvmalloc` 失败（`seg_alloc`，`last_bad_sz=0`）与 `loadseg` 失败（`last_bad_sz=2345`、`last_bad_pages=1`）；
- 4000 字节参数的 F9 越过栈检查提交成功：echo 映像 + 栈和 guard 共 4 页，`sp=0x3030` 比 `stackbase=0x3000` 高 48 字节，新程序序言 `addi sp,sp,-64` 后写入 `0x2ff8` 踩 guard 页，`scause 0xf pid=13 sepc=0xa`，父进程 `status=-1`；
- 4060 字节参数的 F10 在指针数组下沉后 `sp=0x2ff0 < 0x3000` 触发 `arg_space`，`bad:` 只释放刚建的 4 页新表（`last_bad_sz=16384`、`last_bad_pages=4`，与 F9 的 `last_new_pages=4` 相同），旧 6 页映像原样保留（子进程 `ret=-1 before_sz=after_sz=24576`）；
- `exec("/echo", (char **)0x2)` 在 `sys_exec` 取 argv 指针时失败（`arg_fail=1`），`exec` 计数不动；F12 正常提交 `ok == commit_old_free == 6`，`last_argc=2`。

`verify_results.py` 按 `kexec/sys_exec` 源码语义离线校验 661 项全过。

## 复现

```bash
./run.sh
python3 verify_results.py results
```

`verify_results.py` 输出 `checks=661 errors=0`。

## 文件

- `xv6-execstat.patch`：只读计数补丁（8 文件 +140/−15，含 `SYS_execstat 34`）
- `execprobe.c`：七个坏 ELF 副本、不存在路径、坏 argv 指针、两个栈边界参数与正常对照，共十二个场景
- `qemu_driver.py` / `experiment.sh` / `run.sh`：串口驱动、构建、跑测与还原
- `verify_results.py`：离线校验
- `results/`：环境、源码快照、探针日志、摘要、串口日志、还原校验与 `upstream-*.diff`

教程：https://geek-doc.cn/xv6/expert/xv6-exec-address-space-rebuild.html
