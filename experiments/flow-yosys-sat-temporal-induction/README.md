# flow-yosys-sat-temporal-induction

**对应教程**：https://geek-doc.cn/eda/flow-yosys-sat-temporal-induction.html

用 Yosys 0.33 内建 `sat` pass 对比有界模型检查（BMC，`-seq N`）与时序归纳（`-tempinduct`）对同一条安全属性的不同结论。三只 4 位计数器共用属性 `safe = (count < 10)`：

| 设计 | 行为 |
|---|---|
| `cnt_good.v` | 模 10 计数器，0–9 循环，带 `initial count_r = 0` 初态约束 |
| `cnt_bad.v` | 从 9 跳转到唯一坏状态 12（0xc），再回到 0；坏状态需连续 10 次使能可达 |
| `cnt_good_noinit.v` | 与 good 相同的转移逻辑，但不写 `initial`，初态对求解器自由 |

## 六个实验场景

| 场景 | 命令要点 | 实测结论 |
|---|---|---|
| case1 good BMC seq=12 | `sat -seq 12 -prove safe 1` | 12 拍内无反例，SUCCESS（只对有界深度负责） |
| case2 bad BMC seq=5 | 同上，深度 5 | 浅层假通过：SUCCESS，坏状态还够不着 |
| case3 bad BMC seq=12 | 加 `-show count -show safe` | FAIL，trace 显示第 12 拍 count=12、safe=0 |
| case4 good 时序归纳 | `-tempinduct -seq 2` | 长度 1 的 base case 与 induction step 同时 proven，属性对任意拍数成立 |
| case5 noinit 时序归纳 | 无 `initial` 设计 | 日志先报 `No constraints for initial state found.`，base case FAIL，求解器任选初态 10（0xa） |
| case6 bad 时序归纳 | 同一坏设计 | 长度 1–8 base 成立但 induction step 连续失败，长度 9 base case FAIL（合法初态下 9 步可达坏状态） |

注意 yosys 的 `sat` 即使给出 `model found: FAIL!`  verdict，进程退出码仍是 0；自动化只能解析 verdict 文本判定，不能只看退出码。场景 5 与 6 的 FAIL 是两种不同语义：前者是初态未约束导致 base case 平凡失败，后者是属性本身不成立。

## 复现

需要 Docker 镜像 `geek-eda:0.4-flow`（Yosys 0.33 + Icarus Verilog 12.0）：

```bash
# 四个通过/有界结论场景
docker run --rm -v "$PWD":/work -w /work geek-eda:0.4-flow bash run-green.sh

# 两个归纳失败场景（未知初态、坏设计）
docker run --rm -v "$PWD":/work -w /work geek-eda:0.4-flow bash run-fail.sh
```

宿主机上也可以 `make run`（两脚本顺序执行）或 `make green` / `make fail` 单跑。

## 文件

- `cnt_good.v` / `cnt_bad.v` / `cnt_good_noinit.v`：三只计数器与同一条 safe 属性
- `run-green.sh`：case1–case4，BMC 有界证明、浅层假通过、BMC 反例 trace、归纳全长度证明
- `run-fail.sh`：case5–case6，未知初态 base case 失败与坏设计归纳长度抬升失败
- `Makefile`：docker 封装目标 `run` / `green` / `fail` / `clean`
