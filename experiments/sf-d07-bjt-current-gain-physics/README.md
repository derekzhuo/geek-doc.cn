# BJT 放大物理：电流增益的三个因子动画与教学算例

**对应教程**：https://geek-doc.cn/semiconductor/devices/bjt-current-gain-physics.html

这个实验用一段 12 秒循环动画和一份计算脚本回答一个问题：NPN 管在正向放大区，凭什么基极流入 1 份电流，集电极能扛住约 100 份？画面依次呈现发射结注入、基区输运、集电结收集与 α/β 合成，右侧面板同步给出当前环节的公式与教学算例数值。

## 文件

| 文件 | 用途 |
|---|---|
| `bjt-current-gain-physics.html` | 单文件 Canvas 动画，无外部依赖，与站内 `/concept-demos/bjt-current-gain-physics.html` 逐字节一致 |
| `render-gif.sh` | 用 Chrome 无头模式按 `?t=` 截帧，再由 ImageMagick 合成慢速 GIF |
| `bjt-current-gain-physics.gif` | 900×507、72 帧 @ 6 fps、12 s 的循环动图，便于在不支持 HTML 的环境查看 |
| `verify-calc.py` | 教学算例复核脚本：按三因子公式算出文章表 1、表 2 与 α≈0.990、β≈99.7 |

## 打开与操作

直接用浏览器打开 `bjt-current-gain-physics.html`。无参数时自动循环，页面提供重置、上一阶段、暂停/播放、下一阶段按钮；也支持空格暂停或继续、右方向键进入下一阶段、左方向键回上一阶段、`R` 回到开头。系统开启“减少动态效果”时，初始停在集电结收集阶段，可手动播放。

动画周期为 12 秒，每个阶段 3 秒，可用 URL 参数直接定位确定帧：

```text
bjt-current-gain-physics.html?t=1
bjt-current-gain-physics.html?t=4
bjt-current-gain-physics.html?t=7
bjt-current-gain-physics.html?t=10
```

`t` 的单位是秒。带 `t` 参数时只绘制指定时刻的画面并隐藏播放控件，便于逐帧核对。也可以使用 `?scene=inject`、`?scene=transport`、`?scene=collect`、`?scene=combine`，或用 `?step=1` 到 `?step=4` 定位阶段。

## 四个阶段

| 时间范围 | 阶段 | 画面重点 |
|---|---|---|
| 0–3 秒 | 发射结注入 | N+ 发射区向 P 基区注入大量电子，基区只回注少量空穴；γ ≈ 0.995 |
| 3–6 秒 | 基区输运 | 电子作为基区少子扩散穿过薄基区，途中少量复合；α_T ≈ 0.995 |
| 6–9 秒 | 集电结收集 | 反偏电场由集电区指向基区，电子受力方向相反，被扫入集电区；M ≈ 1 |
| 9–12 秒 | 合成电流增益 | α = γ·α_T·M ≈ 0.990，β = α/(1−α) ≈ 99.7；每 100 份发射极电流中 I_C 99.0、I_B 1.0 |

## 导出 GIF

```bash
cd experiments/sf-d07-bjt-current-gain-physics
./render-gif.sh "$PWD/bjt-current-gain-physics.html" "$PWD/bjt-current-gain-physics.gif" 12 6 900 64
```

脚本按 `t = 帧号 / fps` 逐帧截 1080×608 画面（双 worker），再用 `magick -resize 900x -layers Optimize -colors 64` 合成。站内导出用的是 `render-anim-gif.cjs`（同参数：`--duration 12 --fps 6 --width 900 --min-width 720 --max-kb 1980 --viewport 1080x608`），结果同为 72 帧、6 fps、12 s，体积约 660 KB。

## 教学算例复核

```bash
python3 verify-calc.py
```

参数：D_nB = 10 cm²/s、τ_nB = 100 ns（L_nB = 10 µm）、D_pE = 1 cm²/s、L_pE = 0.1 µm，W_B = 1 µm，N_D/N_A = 200，M = 1。脚本复现文章两张表：W_B 从 0.5 到 4 µm 时 α_T 从 0.9988 降到 0.9250、β 从 159.8 降到 11.6；掺杂比从 100 到 500 时 γ 从 0.9901 升到 0.9980、β 从 66.4 升到 142.6。表里的 β 用未取整的中间值计算（γ ≈ 0.995025、α_T ≈ 0.995021，α ≈ 0.990070，β ≈ 99.71），近似式 1/[(1−γ)+(1−α_T)] 给出 100.46。

## 适用边界

- 动画中的载流子数量、位置、耗尽区宽度和速度都是教学示意，不按真实器件尺寸、掺杂比例和时间尺度绘制，不是器件求解器结果。
- 教学算例只用于展示参数量级与敏感性，不对应任何一款具体型号或工艺的实测数据。
- 公式适用于均匀基区、短基区、无漂移场、低注入水平的标准近似；重掺杂的带隙变窄、俄歇复合、大注入增益滚降、厄利效应与雪崩倍增均在正文作为边界说明，未在算例中建模。
