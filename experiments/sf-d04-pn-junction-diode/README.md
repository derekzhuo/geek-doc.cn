# PN 结与二极管原理动画

**对应教程**：https://geek-doc.cn/semiconductor/devices/pn-junction-diode-principle.html

这个实验用一段 9 秒循环动画回答一个问题：P 型半导体和 N 型半导体接触后，为什么外加电压的极性会改变电流大小？画面把载流子扩散、固定离子、耗尽层、内建电场以及正偏、反偏放在同一套截面示意中，便于对照势垒变化与载流子运动。

## 文件

| 文件 | 用途 |
|---|---|
| `pn-junction.html` | 单文件 Canvas 动画，无外部依赖，可用浏览器直接打开 |
| `render-gif.sh` | 用 Chrome 无头模式逐帧截图，再由 ImageMagick 合成 GIF |
| `pn-junction.gif` | 已导出的 900×507 循环动画，便于在不支持 HTML 的环境中查看 |

## 打开与操作

直接用浏览器打开 `pn-junction.html`。无参数时自动循环，页面提供暂停、重置和进入下一阶段的按钮；也支持空格暂停或继续、右方向键进入下一阶段、`R` 回到开头。系统开启“减少动态效果”时，初始停在平衡阶段，可手动播放。

动画时间轴可用 URL 参数定位：

```text
pn-junction.html?t=1.0
pn-junction.html?t=3.0
pn-junction.html?t=5.0
pn-junction.html?t=7.6
```

`t` 的单位是秒，周期为 9 秒。带 `t` 参数时只绘制指定时刻的确定帧，并隐藏播放控件，便于截图和逐帧核对。

## 导出 GIF

依赖：

- macOS 或其他可运行 Chrome/Chromium 无头模式的系统；
- Chrome/Chromium；
- ImageMagick 7 的 `magick` 命令；
- Python 3，用于帧数和时间参数计算；
- zsh。

在本目录执行：

```bash
./render-gif.sh "$PWD/pn-junction.html" "$PWD/pn-junction.gif" 9.0 12.5 900 160
```

参数依次是 HTML 绝对路径、输出 GIF、时长、帧率、宽度和颜色数。Chrome 不在默认 macOS 位置时，用 `CHROME` 指定可执行文件：

```bash
CHROME=/path/to/chrome ./render-gif.sh "$PWD/pn-junction.html" "$PWD/pn-junction.gif"
```

导出后可检查尺寸、帧数和每帧延迟：

```bash
magick identify pn-junction.gif
```

## 四个阶段

| 时间范围 | 阶段 | 画面重点 |
|---|---|---|
| 0–1.8 秒 | 接触与扩散 | 空穴由 P 向 N、电子由 N 向 P，界面附近出现复合 |
| 1.8–3.8 秒 | 耗尽层与内建电场 | P 侧固定负离子、N 侧固定正离子显现，电场由 N 指向 P，扩散与漂移趋向平衡 |
| 3.8–6.2 秒 | 正向偏置 | P 接正、N 接负，耗尽层变窄，载流子持续越过结区，外电路出现电流示意 |
| 6.2–9.0 秒 | 反向偏置 | P 接负、N 接正，耗尽层变宽，势垒升高，画面标出电流近似为零 |

## 教学模型边界

这是一份机制示意，不是 TCAD 器件仿真、SPICE 电路仿真或实测记录。载流子数量、粒子位置、耗尽层宽度、离子间距和运动速度都不按真实器件比例绘制，也不对应某一组掺杂浓度、结面积、温度或外加电压。

画面中的“电流点”只表示导通与截止的定性差别，不能用来读取电流大小；“I ≈ 0”表示通常反向电流相对正向电流很小，不表示严格为零。真实 PN 结还存在反向漏电、耗尽区产生、击穿、结电容、扩散电容和反向恢复等效应，具体数值必须结合器件结构、材料、温度和数据手册或实验测量。
