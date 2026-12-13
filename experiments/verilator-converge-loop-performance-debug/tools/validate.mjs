// 功能等价与阴性对照对账。任一检查不过即 exit 1。
import { readFileSync, existsSync } from 'node:fs';

const ROOT = new URL('..', import.meta.url).pathname;
const R = (name) => readFileSync(`${ROOT}results/${name}`, 'utf8');

let failures = 0;
const check = (label, cond, detail = '') => {
  console.log(`${cond ? 'PASS' : 'FAIL'}  ${label}${detail ? ' — ' + detail : ''}`);
  if (!cond) failures += 1;
};

const checksumOf = (name) =>
  R(name).trim().split('\n')[1].split('\t')[1];

// 1. loop 与 flat 逐拍输出必须逐字节相同（零延迟同不动点）
const edgeLoop = R('func_loop.edge.tsv');
const edgeFlat = R('func_flat.edge.tsv');
check('逐拍输出对账：ring_loop == ring_flat（前 64 拍）', edgeLoop === edgeFlat);

// 2. 全周期 checksum 必须相同
const csLoop = checksumOf('func_loop.checksum.tsv');
const csFlat = checksumOf('func_flat.checksum.tsv');
check('全周期指纹对账：loop checksum == flat checksum', csLoop === csFlat,
      `loop=${csLoop} flat=${csFlat}`);

// 3. window 末值：loop 与 flat 全等；cut 跳过预热窗 0 后全等
const winLoop = R('func_loop.window.tsv').trim().split('\n');
const winFlat = R('func_flat.window.tsv').trim().split('\n');
check('窗口末值对账：loop == flat 全窗口', winLoop.join() === winFlat.join());
const winCut = R('func_cut.window.tsv').trim().split('\n');
const tail = (arr) => arr.slice(1).join();
check('窗口末值对账：cut（跳过预热窗 0）== loop', tail(winCut) === tail(winLoop),
      `${winCut.length - 1} 个保持窗一致`);

// 4. 阴性对照：perturb 指纹必须改变，且逐拍记录也不同
const csPerturb = checksumOf('func_loop_perturb.checksum.tsv');
check('阴性对照：pri 扰动被 checksum 抓到', csPerturb !== csLoop,
      `normal=${csLoop} perturb=${csPerturb}`);
check('阴性对照：扰动反映到逐拍输出',
      R('func_loop_perturb.edge.tsv') !== edgeLoop);

// 5. 确定性：独立进程复跑逐字节一致
check('确定性复跑：checksum 与 edge 逐字节一致',
  checksumOf('rerun_loop.checksum.tsv') === csLoop &&
  R('rerun_loop.edge.tsv') === edgeLoop);

// 6. cut 模型 C++ 金模型逐拍自检通过
const funcLog = existsSync(`${ROOT}results/functional.log`)
  ? R('functional.log') : '';
check('打拍模型自检：cut 每拍匹配 C++ 金模型',
  funcLog.includes('SELF_CHECK PASS'));

// 7. 振荡环运行时不收敛证据
const oscLog = existsSync(`${ROOT}results/osc-runtime.log`)
  ? R('osc-runtime.log') : '';
check('振荡环：运行时撞收敛上限并中止（exit 134 + did not converge）',
  oscLog.includes('osc exit=134') &&
  oscLog.includes('did not converge'));

if (failures > 0) {
  console.error(`${failures} check(s) failed`);
  process.exit(1);
}
console.log('ALL CHECKS PASSED');
