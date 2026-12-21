# walk 实验结果

- 选定的 walk 记录：6 条
- va=0：exec 新页表的 L2/L1 均触发分配，walk 返回时 L0 仍为 0。
- mappages 写入叶子后，walkaddr 以 alloc=0 再次查询并看到有效叶子。
- 恢复未插桩源码后：75/75 项 OK，failed=0，unfinished=0。
- 测试阶段：519.071 秒（主机串口观测口径）。

所有自动一致性检查通过。
