// 功能等价对账 + 阴性对照签名校验。任何一条不满足即 exit 1。
import { readFileSync } from 'node:fs';

const ROOT = new URL('..', import.meta.url).pathname;
const R = (name) => readFileSync(`${ROOT}results/${name}`, 'utf8');

let failures = 0;
const check = (label, cond, detail = '') => {
  console.log(`${cond ? 'PASS' : 'FAIL'}  ${label}${detail ? ' — ' + detail : ''}`);
  if (!cond) failures += 1;
};

// 1. 两种结构的逐模块 checksum 与采样次数必须完全一致
const csDupe = R('func_dupe.checksum.tsv');
const csShared = R('func_shared.checksum.tsv');
check('checksum 对账：重复生成 == 共享生成', csDupe === csShared);

// 2. 前 64 个采样事件（时刻/模块/数据/checksum/序号）必须逐条一致
const edgeDupe = R('func_dupe.edge.tsv');
const edgeShared = R('func_shared.edge.tsv');
check('边沿序列对账：采样事件逐条一致', edgeDupe === edgeShared,
      `${edgeDupe.trim().split('\n').length - 1} 条事件`);

// 3. 恢复复跑必须与首次结果逐字节一致（确定性）
const csRecover = R('recover_dupe.checksum.tsv');
check('恢复复跑：结果逐字节一致', csRecover === csDupe);

// 4. 阴性对照 A：0 号时钟相位错开半拍，对账必须抓到差异
const csPhase = R('func_dupe_phase.checksum.tsv').trim().split('\n');
const csNormal = csDupe.trim().split('\n');
check('阴性对照：相位错位被 checksum 抓到', csPhase[1] !== csNormal[1],
      `normal=${csNormal[1].split('\t')[1]} phase=${csPhase[1].split('\t')[1]}`);
check('阴性对照：相位错位反映到边沿时刻',
      R('func_dupe_phase.edge.tsv') !== edgeDupe);

// 5. 阴性对照 B：0 号分频使能初值错开一拍，采样次数不变但采样点变化，
//    checksum 必须不同（同次数、不同数据）
const csEnmm = R('func_dupe_enmm.checksum.tsv').trim().split('\n');
const cs0Normal = csNormal[1].split('\t')[1];
const cs0Enmm = csEnmm[1].split('\t')[1];
check('阴性对照：使能相位差异被 checksum 抓到', cs0Normal !== cs0Enmm,
      `normal=${cs0Normal} en_mismatch=${cs0Enmm}`);

// 6. 阴性对照只允许污染 0 号模块，其余 7 个模块必须保持一致
let othersDirty = 0;
for (let i = 2; i <= 8; i++) {
  if (csPhase[i] !== csNormal[i] || csEnmm[i] !== csNormal[i]) othersDirty += 1;
}
check('故障隔离：仅 0 号模块受影响，其余模块不变', othersDirty === 0);

if (failures > 0) {
  console.error(`validate failed: ${failures} check(s)`);
  process.exit(1);
}
console.log('validate ok: 6/6 checks passed');
