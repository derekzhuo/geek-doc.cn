import fs from 'node:fs';

const [file, mode] = process.argv.slice(2);
if (!file || !['normal', 'fault'].includes(mode)) {
  console.error('usage: node check.mjs results.csv normal|fault');
  process.exit(2);
}

// Independent specification: this table does not read or reuse RTL decode logic.
const legalNext = { '000': '001', '001': '011', '011': '010', '010': '000' };
const expected = [];
for (const [name, code] of [['LEGAL_IDLE','000'],['LEGAL_LOAD','001'],['LEGAL_RUN','011'],['LEGAL_DONE','010']]) {
  const next = legalNext[code];
  expected.push({ scenario:name, injected:code, final:next,
    busy:(next === '001' || next === '011') ? '1' : '0',
    done:next === '010' ? '1' : '0' });
}
for (const code of ['100','101','110','111'])
  expected.push({ scenario:`CAST${parseInt(code,2)}`, injected:code, final:'000', busy:'0', done:'0' });
expected.push({ scenario:'FORCE6', injected:'110', final:'000', busy:'0', done:'0' });
expected.push({ scenario:'X', injected:'xxx', final:'000', busy:'0', done:'0' });

const lines = fs.readFileSync(file, 'utf8').trim().split('\n');
const header = 'scenario,injected,final,busy,done,cumulative_checks,status';
const problems = [];
if (lines[0] !== header) problems.push('bad header');
const rows = lines.slice(1).map(line => {
  const [scenario,injected,final,busy,done,cumulative_checks,status] = line.split(',');
  return {scenario,injected,final,busy,done,cumulative_checks,status};
});
if (rows.length !== expected.length) problems.push(`row count ${rows.length} != ${expected.length}`);
let cumulative = 0;
const expectedChecks = { LEGAL_IDLE:4, LEGAL_LOAD:4, LEGAL_RUN:4, LEGAL_DONE:4,
  CAST4:4, CAST5:4, CAST6:4, CAST7:4, FORCE6:5, X:6 };
const failed = [];
for (let i = 0; i < Math.min(rows.length, expected.length); i++) {
  const got = rows[i], want = expected[i];
  for (const key of ['scenario','injected','final','busy','done']) {
    const expectedValue = key === 'final' && mode === 'fault' &&
      ['CAST4','CAST5','CAST6','CAST7','FORCE6','X'].includes(want.scenario)
      ? want.injected : want[key];
    if (got[key] !== expectedValue) problems.push(`${want.scenario} ${key}: ${got[key]} != ${expectedValue}`);
  }
  cumulative += expectedChecks[want.scenario];
  if (got.cumulative_checks !== String(cumulative))
    problems.push(`${want.scenario} cumulative checks ${got.cumulative_checks} != ${cumulative}`);
  if (got.status === 'FAIL') failed.push(got.scenario);
  const shouldFail = mode === 'fault' && ['CAST4','CAST5','CAST6','CAST7','FORCE6','X'].includes(want.scenario);
  if ((got.status === 'FAIL') !== shouldFail)
    problems.push(`${want.scenario} unexpected status ${got.status}`);
}
const expectedFailed = mode === 'fault' ? 6 : 0;
if (failed.length !== expectedFailed) problems.push(`failed rows ${failed.length} != ${expectedFailed}`);
if (problems.length) {
  for (const p of problems) console.error(`CHECK_ERROR ${p}`);
  process.exit(1);
}
console.log(`INDEPENDENT_CHECK_PASS mode=${mode} rows=${rows.length} checks=${cumulative} failed_rows=${failed.length}`);
