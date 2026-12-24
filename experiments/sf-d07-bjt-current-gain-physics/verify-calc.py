#!/usr/bin/env python3
"""教学算例复核：BJT 正向放大区共基/共射电流增益的三个因子。

参数（与文章一致）：
  D_nB = 10 cm^2/s, tau_nB = 100 ns  -> L_nB = sqrt(D_nB * tau_nB) = 10 um
  D_pE = 1 cm^2/s,  L_pE = 0.1 um
  W_B 为基区宽度，N_D / N_A 为发射区与基区掺杂比，M = 1（远离雪崩击穿）
公式：
  gamma  = 1 / (1 + (D_pE/D_nB) * (N_A/N_D) * (W_B/L_pE))
  alphaT = 1 / cosh(W_B / L_nB)
  alpha  = gamma * alphaT * M
  beta   = alpha / (1 - alpha)
  beta  ≈ 1 / ((1 - gamma) + (1 - alphaT))   （近似式，用于展示"两项损失相加"）
"""
import math

D_NB, TAU_NB = 10.0, 100e-9
D_PE, L_PE = 1.0, 0.1e-4  # cm
L_NB = math.sqrt(D_NB * TAU_NB)  # cm
W_B = 1.0e-4  # cm, default 1 um
M = 1.0


def gamma_of(nd_over_na, w_b=W_B):
    i_ep_over_i_en = (D_PE / D_NB) * (1.0 / nd_over_na) * (w_b / L_PE)
    return 1.0 / (1.0 + i_ep_over_i_en)


def alpha_t_of(w_b):
    return 1.0 / math.cosh(w_b / L_NB)


def beta_of(alpha):
    return alpha / (1.0 - alpha)


def main():
    print(f"L_nB = {L_NB*1e4:.3f} um, W_B = {W_B*1e4:.2f} um -> W_B/L_nB = {W_B/L_NB:.4f}")
    print("\n表 1  基区宽度扫描（N_D/N_A = 200, M = 1）")
    print("W_B(um)  alpha_T    alpha     beta")
    g200 = gamma_of(200)
    for wb_um in (0.5, 1.0, 2.0, 4.0):
        a_t = alpha_t_of(wb_um * 1e-4)
        a = g200 * a_t * M
        print(f"{wb_um:6.1f}  {a_t:8.6f}  {a:8.6f}  {beta_of(a):8.2f}")

    print("\n表 2  掺杂比扫描（W_B = 1 um, M = 1）")
    print("N_D/N_A   gamma      alpha     beta")
    a_t1 = alpha_t_of(W_B)
    for ratio in (100, 200, 500):
        g = gamma_of(ratio)
        a = g * a_t1 * M
        print(f"{ratio:7d}  {g:8.6f}  {a:8.6f}  {beta_of(a):8.2f}")

    g = gamma_of(200)
    a = g * a_t1 * M
    approx = 1.0 / ((1.0 - g) + (1.0 - a_t1))
    print("\n教学算例（gamma=%.6f, alpha_T=%.6f, M=1）" % (g, a_t1))
    print(f"  alpha = {a:.6f} -> beta = {beta_of(a):.2f}")
    print(f"  近似式 1/((1-gamma)+(1-alpha_T)) = {approx:.2f}（展示两项损失相加的量级，非精确值）")
    print(f"  若用两位小数回代：0.990/0.010 = {0.990/0.010:.1f}（差异来自取整，不是矛盾）")


if __name__ == "__main__":
    main()
