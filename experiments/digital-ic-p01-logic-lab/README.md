# digital-ic-p01-logic-lab

> **对应教程**（数字 IC 入门系列 P01 阶段，按学习顺序排列）：
>
> - D001 [为什么计算机只认识 0 和 1](https://geek-doc.cn/chip-design/beginner/seed-why-binary-zero-one.html)
> - D002 [二进制、十进制、十六进制怎样互相换算](https://geek-doc.cn/chip-design/beginner/seed-number-base-conversion.html)
> - D003 [二进制加法为什么是逢二进一](https://geek-doc.cn/chip-design/beginner/seed-binary-addition-carry.html)
> - D004 [原码、反码、补码到底差在哪](https://geek-doc.cn/chip-design/beginner/seed-ones-twos-complement.html)
> - D005 [为什么现代芯片几乎只用补码](https://geek-doc.cn/chip-design/beginner/seed-why-twos-complement.html)
> - D006 [补码的符号扩展为什么直接复制符号位](https://geek-doc.cn/chip-design/beginner/seed-sign-extension.html)
> - D007 [溢出和进位是一回事吗](https://geek-doc.cn/chip-design/beginner/seed-overflow-vs-carry.html)
> - D008 [BCD 码为什么在钟表和财务芯片里还活着](https://geek-doc.cn/chip-design/beginner/seed-bcd-code-decimal.html)
> - D009 [格雷码为什么相邻值只差 1 位](https://geek-doc.cn/chip-design/beginner/seed-gray-code-reflection.html)
> - D010 [格雷码在什么硬件场景里不可替代](https://geek-doc.cn/chip-design/beginner/seed-gray-code-hardware.html)
> - D012 [奇偶校验码怎样用 1 位抓住奇数个错](https://geek-doc.cn/chip-design/beginner/seed-parity-bit-error-detection.html)
> - D013 [汉明码定位错误：用三组偶校验算出是哪一位](https://geek-doc.cn/chip-design/beginner/seed-hamming-error-location.html)（上线后生效）

数字 IC 入门第一阶段（数制、编码与逻辑代数）的配套实验包。每个脚本把文章里的一个关键机制做成可运行的演算过程：无参运行即输出内置算例的完整推导，也可以传入自己的参数反复试验。只依赖 Python 3 标准库，不需要任何开发板或 EDA 工具。

## 环境

- Python 3.8 及以上，命令行可直接调用 `python3`。
- 无第三方依赖，不需要虚拟环境，Windows / macOS / Linux 均可运行。

## 脚本与文章对照

| 脚本 | 配套 | 演算内容 |
|---|---|---|
| `quantize.py` | D001 | 双阈值判决：连续电压如何被切成 0 / 不确定区 / 1，噪声容限内的干扰为何翻不了案 |
| `base_convert.py` | D002 | 除基取余的完整步骤、位权展开验证，二/十/十六进制互转 |
| `binary_add.py` | D003 | 逐位全加过程，每一拍的进位产生与传递 |
| `signed_codes.py` | D004、D005 | 原码/反码/补码三码对照，补码把减法统一成加法 |
| `sign_extend.py` | D006 | 8→16→32 位符号扩展，并对照负数错误补 0 的后果 |
| `overflow_carry.py` | D007 | 同一次加法的无符号进位 C 与有符号溢出 V，四种标志组合 |
| `bcd_decimal.py` | D008 | 8421-BCD 编码、非法码组拒绝，BCD 加法 +6 校正与逐位进位传播 |
| `gray_reflection.py` | D009 | 格雷码反射构造、相邻汉明距离恒为 1 的断言、与异或公式等价性及翻转位数对照 |
| `gray_sampling.py` | D010 | 二进制多位跳变的中间采样值、格雷码旧值/新值对照，以及非连续跳变反例 |
| `parity_check.py` | D012 | 偶校验编码与校验子计算，无翻转/单错/双错/三错四算例，穷举 256 种错误图样验证奇数翻转必检出、偶数翻转必漏检 |
| `hamming_code.py` | D013 | Hamming(7,4) 编码、三组偶校验校验子定位出错位置、单错修复，双错误纠与三错回到 000 的边界，穷举 112 个单错与 21 种双翻转 |

## 运行方式

单个脚本直接运行，看内置算例：

```bash
python3 base_convert.py
```

大多数脚本支持传入自己的参数，例如：

```bash
python3 base_convert.py 42 --base 16        # 把 42 转成十六进制并看推导
python3 binary_add.py 255 1                 # 观察进位一路传递
python3 signed_codes.py --width 4 1 -1      # 用 4 位位宽做三码对照
python3 sign_extend.py -5                   # 看负数的符号扩展
python3 overflow_carry.py --width 8 200 100 # 8 位下的进位与溢出
python3 bcd_decimal.py 75 86                # 多位数 BCD 加法的连续 +6 修正
python3 gray_reflection.py 4                # 4 位格雷码的反射构造与性质断言
python3 gray_sampling.py                  # 对照位偏斜下的二进制与格雷码采样值
python3 parity_check.py                   # 偶校验四算例与 256 种错误图样穷举
python3 hamming_code.py                   # 汉明码编码、定位修复与双错误纠算例
python3 hamming_code.py 1011 --flip 6     # 自定义数据与翻转位置，看校验子如何报出位置号
python3 quantize.py 0.2 1.5 3.3             # 判决自定义电压序列
```

一键跑完十一个演示和全部自校验：

```bash
bash run.sh          # macOS / Linux
.\run.ps1            # Windows PowerShell
```

自校验也可以单独运行：

```bash
python3 tests/test_check.py
```

看到 `RESULT: PASS 11/11` 即环境与脚本均正常。

## 目录结构

```
digital-ic-p01-logic-lab/
├── README.md
├── START-HERE.md          # 三分钟上手路线
├── quantize.py            # D001 阈值判决
├── base_convert.py        # D002 进制转换
├── binary_add.py          # D003 逐位加法与进位
├── signed_codes.py        # D004/D005 三码对照与补码减法
├── sign_extend.py         # D006 符号扩展
├── overflow_carry.py      # D007 进位与溢出
├── bcd_decimal.py         # D008 BCD 编码与十进制校正加法
├── gray_reflection.py     # D009 格雷码反射构造与相邻性质验证
├── gray_sampling.py       # D010 位偏斜采样与适用边界验证
├── parity_check.py        # D012 偶校验编码、校验子与检错边界
├── hamming_code.py        # D013 Hamming(7,4) 编码、校验子定位与单错修复
├── tests/test_check.py    # 纯标准库自校验
├── run.sh                 # 一键演示 + 自校验（macOS/Linux）
├── run.ps1                # 一键演示 + 自校验（Windows）
├── VERSION
└── CHANGELOG.md
```
