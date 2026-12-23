# 二极管 I-V 曲线与温度扫描

**对应教程**：https://geek-doc.cn/semiconductor/devices/diode-iv-curve-real-measure.html

用 ngspice 对一个通用硅二极管教学模型做正向、反向直流扫描，比较 25°C 与 75°C 的曲线，并提取固定电流下的正向压降和指定反压下的电流。

这不是某一具体型号器件的实测数据。模型参数、求解器的数值电导以及温度范围都会影响结果，不能把扫描得到的温度系数直接套用到其他二极管。

## 运行

需要 ngspice 和 Python 3。Python 只使用标准库即可汇总数据。

```bash
bash run.sh
```

脚本依次运行 25°C 和 75°C 扫描，把原始日志写入 `results/ngspice-<温度>.log`，把曲线写入 `results/iv-<温度>.csv`，再生成 `results/key-points.csv` 与 `results/summary.txt`。

如 ngspice 不在 PATH，可指定可执行文件：

```bash
NGSPICE=/path/to/ngspice bash run.sh
```

## 网表与电流方向

- `diode.model`：通用模型，`IS=1e-14 A`、`N=1.0`、`RS=1 Ω`、`XTI=3.0`、`EG=1.11`、`TNOM=27°C`。
- `diode_iv.cir`：25°C 网表。
- `diode_iv_75.cir`：75°C 网表。
- 两个网表均扫描 `V1 = -5 V … 1.2 V`，步长 `0.002 V`，每个温度 3101 个点。
- `.options gmin=1e-15` 将求解器并联数值电导设为 1 fS 量级；反向小电流的底部会受到它和模型漏电共同影响，不能直接解释为真实器件漏电。
- 电压源电流 `i(V1)` 的正方向是从电压源正极流入，因此用 `let id = -i(V1)` 得到从阳极流向阴极的二极管电流。

## 绘图

需要 matplotlib：

```bash
python3 plot_iv.py
```

输出 `results/iv-curves.svg`。图中所有曲线点均直接读取本次生成的 CSV，没有手工填写数据。

`animation.html` 是可直接用浏览器打开的交互帧，内嵌正向扫描数据。`?t=8.4` 可查看确定的温度对比帧，不带参数时自动循环。
