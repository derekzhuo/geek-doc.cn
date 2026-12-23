# MOS 电容反型层动画与复现实验

**对应教程**：https://geek-doc.cn/semiconductor/devices/mos-capacitor-inversion.html

这个实验用一段 12 秒循环动画展示 P 型衬底 MOS 电容的表面状态变化：空穴积累、耗尽层扩展、弱反型和强反型。画面左侧是栅极、氧化层与硅衬底中的电荷，右侧是导带、本征能级、价带和费米能级的弯曲关系。

## 文件

| 文件 | 用途 |
|---|---|
| `mos-capacitor.html` | 单文件 Canvas 动画，无外部依赖，可用浏览器直接打开 |
| `render-gif.sh` | 用 Chrome 逐帧截图，再由 ImageMagick 合成 GIF |
| `mos-capacitor.gif` | 900 px 宽的循环动画，便于在不支持 HTML 的环境中查看 |

## 打开与定位

直接用浏览器打开 `mos-capacitor.html`。无参数时自动循环，页面提供重置、上一阶段、暂停/播放和下一阶段按钮；也支持空格暂停或继续、左右方向键切换阶段、`R` 回到开头。系统开启“减少动态效果”时，初始停在强反型阶段，可手动播放。

动画周期为 12 秒。带 `t` 参数时显示指定秒数的确定帧并隐藏播放控件，例如：

| URL 参数 | 对应画面 |
|---|---|
| `?t=0` | 积累 |
| `?t=4.2` | 耗尽 |
| `?t=7.2` | 弱反型 |
| `?t=10.2` | 强反型 |

也可以使用 `?scene=accumulation`、`?scene=depletion`、`?scene=weak-inversion`、`?scene=strong-inversion`，或 `?step=1` 到 `?step=4`。非法参数会回到初始状态，不会执行参数中的内容。

## 四个阶段

| 时间范围 | 阶段 | 画面重点 |
|---|---|---|
| 0–3 秒 | 积累 | 负栅压吸引空穴到界面，能带向上弯 |
| 3–6 秒 | 耗尽 | 空穴被排斥，固定电离受主显露，耗尽层扩展 |
| 6–9 秒 | 弱反型 | 表面电子增多，少子通过热产生与复合过程逐步建立 |
| 9–12 秒 | 强反型 | 电子在界面形成薄层，表面势与耗尽宽度近似饱和 |

## 导出 GIF

依赖 macOS 上的 Google Chrome、ImageMagick、Python 3 和 zsh。在本目录执行：

```bash
chmod +x render-gif.sh
./render-gif.sh "$PWD/mos-capacitor.html" "$PWD/mos-capacitor.gif" 12.0 12.5 900 160
```

参数依次是 HTML 路径、输出 GIF、时长秒数、帧率、宽度和颜色数。Chrome 不在默认位置时，可通过 `CHROME` 环境变量指定可执行文件。

导出后可检查帧数、尺寸和文件大小：

```bash
magick identify mos-capacitor.gif
ls -lh mos-capacitor.gif
```

## 教学模型边界

这是一份机制示意，不是 TCAD、SPICE 或真实器件测量。载流子数量、粒子位置、耗尽层与反型层厚度、器件尺寸和运动速度都不按真实比例绘制，也不对应某一组掺杂浓度、氧化层厚度、温度、栅压或测量频率。

画面不能用来读取阈值电压、表面势数值、耗尽宽度、少子寿命或电容大小。`φF` 和 `2φF` 是分析表面状态的符号与近似判据，不是外加电压值。真实 MOS C–V 特性还受功函数差、氧化层电荷、界面态、漏电、串联电阻和测试条件影响；定量分析应使用具体工艺参数、器件模型与实测数据。
