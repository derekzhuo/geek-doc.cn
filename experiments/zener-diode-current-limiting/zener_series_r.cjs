#!/usr/bin/env node
/**
 * 稳压管限流电阻工作点计算（BZX55C5V1，教学算例）。
 *
 * 场景：Vin 12 V ±10%，用 BZX55C5V1（Vz 标称 5.1 V，Vz@Iz=5mA 范围 4.8~5.4 V，
 * Ptot=500 mW @ TL=25°C/l=4mm，Zzt<=35Ω@5mA，IZT2=1mA）给一个 0~20 mA 的负载稳压。
 * 求限流电阻 Rs 的取值范围，使稳压管在"输入最低+负载最重"时仍进稳压区，
 * 在"输入最高+负载最轻"时不超功耗。
 *
 * 教学模型：Vz 取标称 5.1 V 做一阶估算；数据手册 Vz 范围、动态电阻在正文单独讨论。
 * 所有数值来自 Vishay BZX55 数据手册 Document 85604 Rev.2.0 (07-Nov-2024)。
 * 这是可复现计算，不是某个具体电路的实测温度/效率。
 */

const VZ = 5.1;            // 标称稳压值 V
const VZ_MIN = 4.8;        // Vz@Iz=5mA 下限 V
const VZ_MAX = 5.4;        // Vz@Iz=5mA 上限 V
const PZ_MAX = 0.5;        // 最大耗散 W @ TL=25°C, l=4mm
const IZT = 0.005;         // 测试电流 5 mA
const IZK = 0.001;         // 拐点测试电流 1 mA
const ZZT = 35;            // 动态电阻上限 Ω @ 5mA
const VIN_NOM = 12.0;
const VIN_TOL = 0.10;      // ±10%
const IL_MAX = 0.020;      // 负载电流上限 A
const IL_MIN = 0;          // 负载开路

const vinMin = VIN_NOM * (1 - VIN_TOL);
const vinMax = VIN_NOM * (1 + VIN_TOL);
const izMax = PZ_MAX / VZ;             // 稳压管允许的最大电流

// 约束一：最坏稳压（Vin 最低 + 负载最重）时 Iz >= IZT
//   (vinMin - Vz)/Rs - IL_MAX >= IZT  ->  Rs <= (vinMin - Vz)/(IZT + IL_MAX)
const rsUpper = (vinMin - VZ) / (IZT + IL_MAX);

// 约束二：最坏功耗（Vin 最高 + 负载开路）时 Iz <= izMax
//   (vinMax - Vz)/Rs <= izMax  ->  Rs >= (vinMax - Vz)/izMax
const rsLower = (vinMax - VZ) / izMax;

// 选 E12 标准值：在窗口内取最接近窗口中点的一档（兼顾稳压余量与电阻功耗）
const e12 = [82, 100, 120, 150, 180, 220, 270];
const rsMid = (rsLower + rsUpper) / 2;
const rsPicked = e12
  .filter((r) => r >= rsLower && r <= rsUpper)
  .reduce((best, r) => (Math.abs(r - rsMid) < Math.abs(best - rsMid) ? r : best), e12[0]);

function workPoint(vin, il, rs) {
  const ir = (vin - VZ) / rs;       // 电阻电流
  const iz = ir - il;               // 稳压管电流
  const pz = iz * VZ;               // 稳压管耗散
  const pr = ir * ir * rs;          // 电阻耗散
  const regulated = iz >= IZT && iz <= izMax;
  return { vin, il, ir, iz, pz, pr, regulated };
}

const points = [
  workPoint(vinMin, IL_MAX, rsPicked),   // 最坏稳压
  workPoint(vinMax, IL_MIN, rsPicked),   // 最坏功耗
  workPoint(VIN_NOM, IL_MAX, rsPicked),  // 标称重载
  workPoint(VIN_NOM, IL_MIN, rsPicked),  // 标称空载
];

// 负载调整率一阶估算：负载电流从 0 跳到 20mA，Iz 变化 20mA，
// ΔVz ≈ ΔIz × Zzt（用动态电阻上限，给出保守量级）
const dvzLoad = IL_MAX * ZZT;

const fmt = (x, n = 3) => Number(x).toFixed(n);
const out = {
  source: 'Vishay BZX55 series datasheet, Document 85604 Rev.2.0 (07-Nov-2024)',
  model: 'first-order Vz=5.1V; Vz tolerance and dynamic resistance discussed in article',
  limits: {
    vinMin: fmt(vinMin, 2), vinMax: fmt(vinMax, 2),
    izMax_mA: fmt(izMax * 1000, 1),
    rsUpper_Ohm: fmt(rsUpper, 1),
    rsLower_Ohm: fmt(rsLower, 1),
    window: `${fmt(rsLower, 1)} ~ ${fmt(rsUpper, 1)} Ω`,
  },
  rsPicked_Ohm: rsPicked,
  workPoints: points.map((p) => ({
    vin: fmt(p.vin, 2), il_mA: fmt(p.il * 1000, 0),
    ir_mA: fmt(p.ir * 1000, 1), iz_mA: fmt(p.iz * 1000, 1),
    pz_mW: fmt(p.pz * 1000, 0), pr_mW: fmt(p.pr * 1000, 0),
    regulated: p.regulated,
  })),
  loadRegulation: {
    deltaIz_mA: fmt(IL_MAX * 1000, 0),
    Zzt_Ohm: ZZT,
    deltaVz_mV: fmt(dvzLoad * 1000, 0),
    note: 'first-order estimate using Zzt upper bound; typical Zzt is lower',
  },
};

console.log(JSON.stringify(out, null, 2));
