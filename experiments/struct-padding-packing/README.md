# 结构体偏移、大小与数组步长

**对应教程**：https://geek-doc.cn/concepts/cache/struct-padding-packing.html （文章更新后生效）

这个程序只读取 `sizeof`、`offsetof` 和 `_Alignof`，不做性能基准。`Mixed` 与 `Reordered` 的成员集合相同，声明顺序不同；`Packed` 展示 GNU `packed` 属性对偏移、大小和对齐的影响。

## 复现

```bash
make run
```

也可以指定编译器：

```bash
make clean run CC=clang
```

原始输出位于 `results/layout-x86-64-gcc.txt`，测量环境为 Linux x86-64、GCC 13.3.0。示例数值对应 x86-64 System V ABI 与该编译器；其他架构、32 位 ABI、Windows 或特殊编译选项下可能不同。不要把这些数值当成跨平台二进制协议的固定布局。

`Packed` 仅用于观察布局。需要以可移植方式读取紧凑外部数据时，应按协议逐字段解码，或把未对齐字节通过 `memcpy` 复制到正确对齐的局部对象，不要把 packed 成员的地址直接传给普通 `uint32_t *`。
