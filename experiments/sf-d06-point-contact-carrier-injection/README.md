# 点接触晶体管载流子注入与电流调制动画

**对应教程**：https://geek-doc.cn/semiconductor/devices/point-contact-carrier-injection.html

这个实验用一段 10 秒循环动画解释点接触晶体管的定性工作过程：发射极向 N 型锗注入空穴，空穴在两触点之间扩散、漂移并发生部分复合，反偏集电极收集空穴，随后空穴对集电极势垒和电子电流产生调制。

## 文件

| 文件 | 用途 |
|---|---|
| `point-contact-carrier-injection.html` | 单文件 Canvas 动画，无外部依赖，可用浏览器直接打开 |
| `render-gif.sh` | 用 Chrome 无头模式逐帧截图，再由 ImageMagick 合成 GIF |

## 打开与操作

直接用浏览器打开 `point-contact-carrier-injection.html`。无参数时自动循环，页面提供暂停、重置和进入下一阶段的按钮；也支持空格暂停或继续、右方向键进入下一阶段、`R` 回到开头。系统开启“减少动态效果”时显示静态关键帧，可手动播放。

动画时间轴可用 URL 参数定位：

```text
point-contact-carrier-injection.html?t=0.9
point-contact-carrier-injection.html?t=3.2
point-contact-carrier-injection.html?t=6.0
point-contact-carrier-injection.html?t=8.7
```

`t` 的单位是秒，周期为 10 秒。带 `t` 参数时只绘制指定时刻的确定帧，并隐藏播放控件，便于截图和逐帧核对。也可以使用 `?scene=inject`、`transport`、`collect`、`modulate` 直接进入四个阶段。

## 四个阶段

| 时间范围 | 阶段 | 画面重点 |
|---|---|---|
| 0–2.4 秒 | 发射极空穴注入 | 正偏发射极向 N 型锗注入空穴；近表面 P 型薄层只是早期工作模型，并非所有器件共有的固定掺杂区 |
| 2.4–5.0 秒 | 两触点间输运与复合 | 浓度梯度推动扩散，集电极电场吸引空穴；部分空穴在途中复合，表面和近表面体内都可能参与 |
| 5.0–7.5 秒 | 集电极收集 | 反偏集电极有利于空穴进入触点，集电极电流同时包含空穴和电子分量，负载把电流变化转成电压变化 |
| 7.5–10.0 秒 | 势垒调制与放大条件 | 到达的空穴改变集电极势垒并增强电子流；特定偏置下集电极电流变化可以大于发射极电流变化，输出能量由集电极电源提供 |

## 导出 GIF

依赖：

- macOS、Linux 或其他可运行 Chrome/Chromium 无头模式的系统；
- Chrome/Chromium；
- ImageMagick 7 的 `magick` 命令；
- Python 3；
- zsh。

在本目录执行：

```bash
./render-gif.sh "$PWD/point-contact-carrier-injection.html" \
  "$PWD/point-contact-carrier-injection.gif" 10.0 12.5 900 160
```

参数依次是 HTML 绝对路径、输出 GIF、时长、帧率、宽度和颜色数。Chrome 不在默认 macOS 位置时，用 `CHROME` 指定可执行文件：

```bash
CHROME=/path/to/chrome ./render-gif.sh \
  "$PWD/point-contact-carrier-injection.html" \
  "$PWD/point-contact-carrier-injection.gif"
```

导出后可检查尺寸、帧数和每帧延迟：

```bash
magick identify point-contact-carrier-injection.gif
```

## 教学模型边界

这是一份机制示意，不是 TCAD 器件仿真、SPICE 电路仿真或历史实验数据复现。载流子数量、粒子轨迹、运动速度、接触间距、表面层厚度和动画时间都不按真实器件比例绘制，也不对应某一型号的掺杂、偏置、温度、频率或增益。

画面把连续过程分成四个阶段，只是为了便于观察；真实器件中注入、输运、复合、收集和势垒调制同时发生。“输运区”不是现代双极结型晶体管中边界明确的均匀薄基区，表面态、表面导电层和体内少数载流子输运也不能混为一谈。

“集电极电流变化大于发射极电流变化”只出现在特定器件和偏置条件下，不能推广为所有点接触晶体管的固定倍数。额外输出能量来自集电极回路的直流电源，并非空穴被复制或电荷凭空增加。进行实际电路设计时，必须使用具体器件资料、测量结果和适用的电路模型。
