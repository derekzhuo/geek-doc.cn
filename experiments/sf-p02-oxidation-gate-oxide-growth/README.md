# 热氧化生长与 Deal–Grove 动画

**对应教程**：https://geek-doc.cn/semiconductor/process/oxidation-gate-oxide-growth.html

这个实验目录用一个确定性动画解释硅热氧化的剖面变化：氧化剂进入已有二氧化硅，穿过氧化层，在 Si/SiO₂ 界面与硅反应；新氧化层在界面形成，硅衬底被消耗，扩散路径随膜厚增加而变长。

## 文件

- `oxidation.html`：自包含的 Canvas 动画，无外部库、网络字体或第三方资源。
- `oxidation.gif`：由同一 HTML 的确定性帧导出的循环动画，900×507，共 125 帧。
- `render-gif.sh`：逐帧调用本机 Chrome，再用 ImageMagick 合成 GIF。
- `verify-animation.mjs`：通过 Chrome DevTools Protocol 检查阶段跳转、播放控制、键盘、后台暂停、减少动态效果和移动端布局。

## 打开与操作

直接用现代浏览器打开 `oxidation.html`。完整过程约 10 秒，底部四个阶段按钮可以定格查看；播放按钮或空格键用于暂停、继续，左右方向键可以切换阶段。

用 URL 参数定位到指定秒数时，页面会停在该帧，例如：

```bash
oxidation.html?t=0.8
oxidation.html?t=3.1
oxidation.html?t=5.6
oxidation.html?t=8.5
```

不带参数时自动循环。页面切到后台会停止推进；系统开启“减少动态效果”偏好时，直接显示第二阶段的静态画面。

## 四个阶段看什么

1. **入炉与气氛**：区分气相、已有 SiO₂ 和硅衬底，找到真正的反应界面。
2. **氧化剂扩散**：氧化剂穿过已有氧化层，而不是只在外表面与硅接触。
3. **界面反应**：新 SiO₂ 在界面生成，硅被消耗，界面向衬底内部推进。
4. **增厚与限速**：氧化层越厚，扩散路径越长，生长逐渐由线性行为转向抛物线行为。

画面用界面位置和层厚变化表达约 0.44 倍的硅消耗关系，但不按真实工艺比例绘制。粒子数量、运动速度、阶段时长和颜色都不代表测量结果，也没有给出某台炉管的温度、气体流量、氧化时间或目标厚度。

## 教学模型边界

动画解释机制，不求解 Deal–Grove 方程，也不模拟炉内气流、浓度分布、应力、横向氧化或超薄氧化的初始瞬态。Deal–Grove 参数必须对应具体温度、气氛、压力、晶向和掺杂条件；本目录不提供可直接用于产线的工艺配方。

## 重新验证与导出 GIF

交互验证需要 Chrome 和 Node.js 22 或更新版本：

```bash
node verify-animation.mjs "$PWD/oxidation.html"
```

重新导出 GIF 需要 macOS、Google Chrome、Python 3 和 ImageMagick。Chrome 路径按 macOS 默认安装位置填写，其他平台可通过 `CHROME` 环境变量指定浏览器。

```bash
bash render-gif.sh "$PWD/oxidation.html" "$PWD/oxidation.gif" 10.0 12.5 900 160
```

参数依次为 HTML 路径、输出 GIF 路径、时长 10 秒、每秒 12.5 帧、宽度 900 像素和颜色数 160。当前 GIF 为 125 帧，约 1.6 MB。
