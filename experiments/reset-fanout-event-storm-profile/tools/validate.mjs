import fs from 'node:fs';
import path from 'node:path';
import process from 'node:process';

const root = path.resolve(path.dirname(new URL(import.meta.url).pathname), '..');
const results = path.join(root, 'results');

function readTsv(name) {
  const text = fs.readFileSync(path.join(results, name), 'utf8').trimEnd();
  const lines = text.split('\n');
  const headers = lines[0].split('\t');
  return lines.slice(1).map((line) => {
    const values = line.split('\t');
    return Object.fromEntries(headers.map((header, i) => [header, values[i]]));
  })[0];
}

const rows = ['long', 'short', 'init'].map((mode) => readTsv(`func_${mode}.summary.tsv`));
const [long, short, init] = rows;
let failures = 0;

function check(name, ok, detail = '') {
  if (ok) {
    console.log(`PASS  ${name}`);
  } else {
    failures += 1;
    console.error(`FAIL  ${name} ${detail}`);
  }
}

check('三组稳态周期数一致', rows.every((r) => r.steady_cycles === long.steady_cycles));
check('三组最终 checksum 一致', rows.every((r) => r.checksum === long.checksum),
  rows.map((r) => `${r.mode}=${r.checksum}`).join(' '));
check('三组稳态更新次数一致', rows.every((r) => r.update_count === long.update_count),
  rows.map((r) => `${r.mode}=${r.update_count}`).join(' '));
check('长复位组确实包含 1024 个复位周期', Number(long.reset_cycles) === 1024);
check('短复位组确实包含 64 个复位周期', Number(short.reset_cycles) === 64);
check('仅初始化组只包含 1 个复位周期', Number(init.reset_cycles) === 1);

for (const mode of ['long', 'short', 'init']) {
  const phase = fs.readFileSync(path.join(results, `func_${mode}.phase.tsv`), 'utf8').trimEnd().split('\n');
  const resetBins = phase.slice(1).filter((line) => line.startsWith('reset\t'));
  const steadyBins = phase.slice(1).filter((line) => line.startsWith('steady\t'));
  check(`${mode} 含复位分箱画像`, resetBins.length > 0);
  check(`${mode} 含稳态分箱画像`, steadyBins.length > 0);
}

const resetCost = Number(long.reset_per_cycle_us);
const steadyCost = Number(long.steady_per_cycle_us);
check('长复位单周期成本高于稳态单周期成本', resetCost > steadyCost,
  `reset=${resetCost}us steady=${steadyCost}us`);

if (failures) {
  console.error(`validate failed: ${failures} check(s)`);
  process.exit(1);
}
console.log('validate ok: all checks passed');
